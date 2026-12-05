#import "M7Client.h"
#import "M7Config.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <sys/socket.h>

static NSString *const kM7ErrorDomain = @"com.m7control.error";

NSNotificationName const M7ClientLocalNetworkAccessDidChangeNotification = @"M7ClientLocalNetworkAccessDidChange";

@implementation M7MonitorState
@end

@implementation M7PictureState
@end

@interface M7Client ()
@property (nonatomic, strong) dispatch_queue_t rpcQueue;
@property (nonatomic, assign) NSInteger requestCounter;
@property (nonatomic, readwrite) M7LocalNetworkAccess localNetworkAccess;
@end

@implementation M7Client

+ (instancetype)shared {
    static M7Client *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[M7Client alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _rpcQueue = dispatch_queue_create("com.m7control.rpc", DISPATCH_QUEUE_SERIAL);
        _requestCounter = 1;
    }
    return self;
}

#pragma mark - Local Network access

- (void)noteLocalNetworkAccess:(M7LocalNetworkAccess)access {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.localNetworkAccess == access) return;
        self.localNetworkAccess = access;
        [[NSNotificationCenter defaultCenter] postNotificationName:M7ClientLocalNetworkAccessDidChangeNotification object:self];
    });
}

/// A connection that got through proves access; one that macOS holds back names its reason.
/// Anything else (monitor off, wrong IP) says nothing.
- (void)noteLocalNetworkAccessFromConnection:(nw_connection_t)conn state:(nw_connection_state_t)state {
    if (state == nw_connection_state_ready) {
        [self noteLocalNetworkAccess:M7LocalNetworkAccessGranted];
    } else if (state == nw_connection_state_waiting || state == nw_connection_state_failed) {
        nw_path_t path = nw_connection_copy_current_path(conn);
        if (path && nw_path_get_unsatisfied_reason(path) == nw_path_unsatisfied_reason_local_network_denied) {
            [self noteLocalNetworkAccess:M7LocalNetworkAccessDenied];
        }
    }
}

#pragma mark - Low-Level Serialized JSON-RPC over TLS Port 1516

- (void)performRPCMethod:(NSString *)method
                  params:(nullable NSDictionary *)extraParams
            includeToken:(BOOL)includeToken
              overrideIP:(nullable NSString *)overrideIP
                 timeout:(NSTimeInterval)timeout
              completion:(void (^)(NSDictionary * _Nullable result, NSError * _Nullable error))completion {
    dispatch_async(self.rpcQueue, ^{
        M7Config *cfg = [M7Config shared];
        NSString *host = overrideIP.length > 0 ? overrideIP : cfg.ip;
        NSString *token = cfg.token;

        if (host.length == 0) {
            NSError *err = [NSError errorWithDomain:kM7ErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: @"No monitor IP configured"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }
        if (includeToken && token.length == 0) {
            NSError *err = [NSError errorWithDomain:kM7ErrorDomain code:401 userInfo:@{NSLocalizedDescriptionKey: @"Not paired with monitor"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }

        NSString *reqId = [NSString stringWithFormat:@"%ld", (long)self.requestCounter++];
        NSMutableDictionary *bodyObj = [NSMutableDictionary dictionaryWithDictionary:@{
            @"jsonrpc": @"2.0",
            @"id": reqId,
            @"method": method
        }];

        if (includeToken) {
            NSMutableDictionary *p = [NSMutableDictionary dictionaryWithObject:token forKey:@"AccessToken"];
            if (extraParams) [p addEntriesFromDictionary:extraParams];
            bodyObj[@"params"] = p;
        } else if (extraParams.count > 0) {
            bodyObj[@"params"] = extraParams;
        }

        NSError *jsonErr = nil;
        NSData *bodyData = [NSJSONSerialization dataWithJSONObject:bodyObj options:0 error:&jsonErr];
        if (!bodyData) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, jsonErr); });
            return;
        }

        NSDictionary *result = nil;
        NSError *rpcErr = nil;
        [self syncPostJSON:bodyData toHost:host timeout:timeout outResult:&result outError:&rpcErr];

        dispatch_async(dispatch_get_main_queue(), ^{
            completion(result, rpcErr);
        });
    });
}

- (void)syncPostJSON:(NSData *)bodyData
              toHost:(NSString *)host
             timeout:(NSTimeInterval)timeout
           outResult:(NSDictionary * _Nullable * _Nonnull)outResult
            outError:(NSError * _Nullable * _Nonnull)outError {
    dispatch_queue_t netQ = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    nw_parameters_configure_protocol_block_t configureTLS = ^(nw_protocol_options_t tlsOptions) {
        sec_protocol_options_t secOptions = nw_tls_copy_sec_protocol_options(tlsOptions);
        sec_protocol_options_set_verify_block(secOptions, ^(sec_protocol_metadata_t metadata, sec_trust_t trustRef, sec_protocol_verify_complete_t complete) {
            complete(true);
        }, netQ);
    };

    nw_parameters_t params = nw_parameters_create_secure_tcp(configureTLS, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_endpoint_t endpoint = nw_endpoint_create_host(host.UTF8String, "1516");
    nw_connection_t conn = nw_connection_create(endpoint, params);
    nw_connection_set_queue(conn, netQ);

    NSString *headerStr = [NSString stringWithFormat:
        @"POST / HTTP/1.1\r\n"
        @"Host: %@:1516\r\n"
        @"Accept: application/json\r\n"
        @"Content-Type: application/json\r\n"
        @"Content-Length: %lu\r\n"
        @"Connection: close\r\n\r\n",
        host, (unsigned long)bodyData.length];
    NSMutableData *reqData = [[headerStr dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [reqData appendData:bodyData];

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSMutableData *received = [NSMutableData data];
    __block BOOL finished = NO;
    __block NSError *transportError = nil;

    void (^finishOnce)(NSError * _Nullable) = ^(NSError * _Nullable err) {
        if (finished) return;
        finished = YES;
        transportError = err;
        nw_connection_cancel(conn);
        dispatch_semaphore_signal(sem);
    };

    __block void (^recvLoop)(void);
    __weak __block void (^weakRecvLoop)(void);
    recvLoop = ^{
        nw_connection_receive(conn, 1, 65536, ^(dispatch_data_t content, nw_content_context_t context, bool isComplete, nw_error_t error) {
            if (content) {
                dispatch_data_apply(content, ^bool(dispatch_data_t region, size_t offset, const void *buffer, size_t size) {
                    [received appendBytes:buffer length:size];
                    return true;
                });
            }

            // Fast completion as soon as full HTTP body has arrived
            NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
            NSRange sepRange = [received rangeOfData:sep options:0 range:NSMakeRange(0, received.length)];
            if (sepRange.location != NSNotFound) {
                NSData *hdrData = [received subdataWithRange:NSMakeRange(0, sepRange.location)];
                NSString *hdrText = [[NSString alloc] initWithData:hdrData encoding:NSUTF8StringEncoding];
                NSInteger contentLen = -1;
                for (NSString *line in [hdrText componentsSeparatedByString:@"\r\n"]) {
                    NSRange colon = [line rangeOfString:@":"];
                    if (colon.location != NSNotFound) {
                        NSString *key = [[line substringToIndex:colon.location] lowercaseString];
                        if ([key isEqualToString:@"content-length"]) {
                            contentLen = [[[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] integerValue];
                            break;
                        }
                    }
                }
                NSUInteger bodyOffset = sepRange.location + sepRange.length;
                if (contentLen >= 0 && (NSInteger)(received.length - bodyOffset) >= contentLen) {
                    finishOnce(nil);
                    return;
                }
            }

            if (isComplete || error) {
                NSError *err = nil;
                if (error && received.length == 0) {
                    err = [NSError errorWithDomain:kM7ErrorDomain code:503 userInfo:@{NSLocalizedDescriptionKey: @"Monitor unreachable"}];
                }
                finishOnce(err);
            } else {
                if (weakRecvLoop) weakRecvLoop();
            }
        });
    };
    weakRecvLoop = recvLoop;

    nw_connection_set_state_changed_handler(conn, ^(nw_connection_state_t state, nw_error_t error) {
        [self noteLocalNetworkAccessFromConnection:conn state:state];
        if (state == nw_connection_state_ready) {
            dispatch_data_t d = dispatch_data_create(reqData.bytes, reqData.length, netQ, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
            nw_connection_send(conn, d, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t sendErr) {
                if (sendErr) {
                    finishOnce([NSError errorWithDomain:kM7ErrorDomain code:503 userInfo:@{NSLocalizedDescriptionKey: @"Failed sending request"}]);
                } else {
                    recvLoop();
                }
            });
        } else if (state == nw_connection_state_failed || state == nw_connection_state_waiting) {
            if (state == nw_connection_state_failed) {
                finishOnce([NSError errorWithDomain:kM7ErrorDomain code:503 userInfo:@{NSLocalizedDescriptionKey: @"Cannot connect to monitor"}]);
            }
        }
    });

    nw_connection_start(conn);
    long timedOut = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
    if (timedOut != 0) {
        nw_connection_cancel(conn);
        *outError = [NSError errorWithDomain:kM7ErrorDomain code:504 userInfo:@{NSLocalizedDescriptionKey: @"Monitor timed out"}];
        return;
    }

    if (transportError) {
        *outError = transportError;
        return;
    }

    NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange sepRange = [received rangeOfData:sep options:0 range:NSMakeRange(0, received.length)];
    if (sepRange.location == NSNotFound) {
        *outError = [NSError errorWithDomain:kM7ErrorDomain code:502 userInfo:@{NSLocalizedDescriptionKey: @"Invalid HTTP response"}];
        return;
    }

    NSData *hdrData = [received subdataWithRange:NSMakeRange(0, sepRange.location)];
    NSString *hdrStr = [[NSString alloc] initWithData:hdrData encoding:NSUTF8StringEncoding] ?: @"";
    if (![hdrStr hasPrefix:@"HTTP/1.1 200"] && ![hdrStr hasPrefix:@"HTTP/1.0 200"]) {
        NSString *firstLine = [[hdrStr componentsSeparatedByString:@"\r\n"] firstObject] ?: @"HTTP error";
        *outError = [NSError errorWithDomain:kM7ErrorDomain code:502 userInfo:@{NSLocalizedDescriptionKey: firstLine}];
        return;
    }

    NSData *jsonBody = [received subdataWithRange:NSMakeRange(sepRange.location + sepRange.length, received.length - (sepRange.location + sepRange.length))];
    NSError *parseErr = nil;
    NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:jsonBody options:0 error:&parseErr];
    if (![parsed isKindOfClass:[NSDictionary class]]) {
        *outError = parseErr ?: [NSError errorWithDomain:kM7ErrorDomain code:502 userInfo:@{NSLocalizedDescriptionKey: @"Invalid JSON response"}];
        return;
    }

    // Handle JSON-RPC errors (including bare {"code":-32700} stale token response)
    NSDictionary *rpcError = [parsed[@"error"] isKindOfClass:[NSDictionary class]] ? parsed[@"error"] : nil;
    if (!rpcError && parsed[@"code"] && !parsed[@"result"]) {
        rpcError = @{@"code": parsed[@"code"], @"message": parsed[@"message"] ?: @"Auth error"};
    }
    if (rpcError) {
        NSInteger code = [rpcError[@"code"] integerValue];
        NSString *msg = [rpcError[@"message"] isKindOfClass:[NSString class]] ? rpcError[@"message"] : @"RPC Error";
        if (code == -32010 || code == -32700) {
            *outError = [NSError errorWithDomain:kM7ErrorDomain code:401 userInfo:@{NSLocalizedDescriptionKey: @"Pairing expired — click Pair in Settings"}];
        } else {
            *outError = [NSError errorWithDomain:kM7ErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return;
    }

    NSDictionary *res = [parsed[@"result"] isKindOfClass:[NSDictionary class]] ? parsed[@"result"] : @{};
    *outResult = res;
}

#pragma mark - High-Level Monitor Commands

- (void)fetchStateWithCompletion:(void (^)(M7MonitorState * _Nullable, NSError * _Nullable))completion {
    dispatch_async(self.rpcQueue, ^{
        M7Config *cfg = [M7Config shared];
        NSString *host = cfg.ip;
        NSString *token = cfg.token;
        if (token.length == 0) {
            NSError *err = [NSError errorWithDomain:kM7ErrorDomain code:401 userInfo:@{NSLocalizedDescriptionKey: @"Not paired"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }

        NSDictionary *states = nil;
        NSError *err = nil;
        NSData *b1 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"1", @"method":@"getTVStates", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:b1 toHost:host timeout:3.0 outResult:&states outError:&err];
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }

        NSDictionary *bl = nil;
        NSError *blErr = nil;
        NSData *b2 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"2", @"method":@"backlightControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:b2 toHost:host timeout:3.0 outResult:&bl outError:&blErr];

        NSDictionary *pw = nil;
        NSError *pwErr = nil;
        NSData *b3 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"3", @"method":@"powerControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:b3 toHost:host timeout:3.0 outResult:&pw outError:&pwErr];

        M7MonitorState *st = [[M7MonitorState alloc] init];
        st.volume = [states[@"volume"] respondsToSelector:@selector(integerValue)] ? [states[@"volume"] integerValue] : 0;
        NSString *muteStr = [states[@"mute"] isKindOfClass:[NSString class]] ? [states[@"mute"] lowercaseString] : @"muteoff";
        st.muted = [muteStr isEqualToString:@"muteon"] || [muteStr isEqualToString:@"on"];
        st.inputSource = [states[@"inputSource"] isKindOfClass:[NSString class]] ? states[@"inputSource"] : @"USB-C";
        st.pictureMode = [states[@"pictureMode"] isKindOfClass:[NSString class]] ? states[@"pictureMode"] : @"";
        st.soundMode = [states[@"soundMode"] isKindOfClass:[NSString class]] ? states[@"soundMode"] : @"";
        st.backlight = [bl[@"backlight"] respondsToSelector:@selector(integerValue)] ? [bl[@"backlight"] integerValue] : 25;

        NSString *pwrStr = [pw[@"power"] isKindOfClass:[NSString class]] ? pw[@"power"] : @"powerOn";
        st.powerOn = ![pwrStr isEqualToString:@"powerOff"];

        dispatch_async(dispatch_get_main_queue(), ^{ completion(st, nil); });
    });
}

- (void)fetchPictureStateWithCompletion:(void (^)(M7PictureState * _Nullable, NSError * _Nullable))completion {
    dispatch_async(self.rpcQueue, ^{
        M7Config *cfg = [M7Config shared];
        NSString *host = cfg.ip;
        NSString *token = cfg.token;
        if (token.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil); });
            return;
        }

        M7PictureState *ps = [[M7PictureState alloc] init];
        NSDictionary *res = nil;
        NSError *err = nil;

        NSData *d1 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"10", @"method":@"contrastControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:d1 toHost:host timeout:3.0 outResult:&res outError:&err];
        ps.contrast = [res[@"contrast"] respondsToSelector:@selector(integerValue)] ? [res[@"contrast"] integerValue] : 50;

        res = nil; err = nil;
        NSData *d2 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"11", @"method":@"colorControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:d2 toHost:host timeout:3.0 outResult:&res outError:&err];
        ps.color = [res[@"color"] respondsToSelector:@selector(integerValue)] ? [res[@"color"] integerValue] : 25;

        res = nil; err = nil;
        NSData *d3 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"12", @"method":@"sharpnessControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:d3 toHost:host timeout:3.0 outResult:&res outError:&err];
        ps.sharpness = [res[@"sharpness"] respondsToSelector:@selector(integerValue)] ? [res[@"sharpness"] integerValue] : 10;

        res = nil; err = nil;
        NSData *d4 = [NSJSONSerialization dataWithJSONObject:@{@"jsonrpc":@"2.0", @"id":@"13", @"method":@"brightnessControl", @"params":@{@"AccessToken":token}} options:0 error:nil];
        [self syncPostJSON:d4 toHost:host timeout:3.0 outResult:&res outError:&err];
        ps.blackLevel = [res[@"brightness"] respondsToSelector:@selector(integerValue)] ? [res[@"brightness"] integerValue] : 0;

        dispatch_async(dispatch_get_main_queue(), ^{ completion(ps, nil); });
    });
}

- (void)setBacklight:(NSInteger)value completion:(void (^)(NSInteger, NSError * _Nullable))completion {
    NSInteger clamped = MAX(0, MIN(50, value));
    [self performRPCMethod:@"backlightControl" params:@{@"backlight": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) {
            NSInteger applied = [res[@"backlight"] respondsToSelector:@selector(integerValue)] ? [res[@"backlight"] integerValue] : clamped;
            completion(applied, err);
        }
    }];
}

- (void)setVolume:(NSInteger)value completion:(void (^)(NSInteger, NSError * _Nullable))completion {
    NSInteger clamped = MAX(0, MIN(100, value));
    [self performRPCMethod:@"directVolumeControl" params:@{@"volume": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) {
            NSInteger applied = [res[@"volume"] respondsToSelector:@selector(integerValue)] ? [res[@"volume"] integerValue] : clamped;
            completion(applied, err);
        }
    }];
}

- (void)setMuted:(BOOL)muted completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *val = muted ? @"muteOn" : @"muteOff";
    [self performRPCMethod:@"muteControl" params:@{@"mute": val} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) {
            completion(muted, err);
        }
    }];
}

- (void)setInputSource:(NSString *)source completion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion {
    [self performRPCMethod:@"inputSourceControl" params:@{@"inputSource": source} includeToken:YES overrideIP:nil timeout:4.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) {
            NSString *applied = [res[@"inputSource"] isKindOfClass:[NSString class]] ? res[@"inputSource"] : source;
            completion(applied, err);
        }
    }];
}

- (void)setPower:(BOOL)on completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *val = on ? @"powerOn" : @"powerOff";
    [self performRPCMethod:@"powerControl" params:@{@"power": val} includeToken:YES overrideIP:nil timeout:4.0 completion:^(NSDictionary *res, NSError *err) {
        if (on && err) {
            // Standby monitors sometimes refuse powerOn or drop TLS — fall back to Wake-on-LAN
            [self sendWakeOnLAN];
        }
        if (completion) {
            completion(on, err);
        }
    }];
}

- (void)setContrast:(NSInteger)value completion:(void (^)(NSError * _Nullable))completion {
    NSInteger clamped = MAX(0, MIN(50, value));
    [self performRPCMethod:@"contrastControl" params:@{@"contrast": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) completion(err);
    }];
}

- (void)setColor:(NSInteger)value completion:(void (^)(NSError * _Nullable))completion {
    NSInteger clamped = MAX(0, MIN(50, value));
    [self performRPCMethod:@"colorControl" params:@{@"color": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) completion(err);
    }];
}

- (void)setSharpness:(NSInteger)value completion:(void (^)(NSError * _Nullable))completion {
    NSInteger clamped = MAX(0, MIN(20, value));
    [self performRPCMethod:@"sharpnessControl" params:@{@"sharpness": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) completion(err);
    }];
}

- (void)setBlackLevel:(NSInteger)value completion:(void (^)(NSError * _Nullable))completion {
    NSInteger clamped = MAX(-5, MIN(5, value));
    [self performRPCMethod:@"brightnessControl" params:@{@"brightness": @(clamped)} includeToken:YES overrideIP:nil timeout:3.0 completion:^(NSDictionary *res, NSError *err) {
        if (completion) completion(err);
    }];
}

- (void)pairWithIP:(NSString *)ip completion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion {
    [self performRPCMethod:@"createAccessToken" params:nil includeToken:NO overrideIP:ip timeout:70.0 completion:^(NSDictionary *res, NSError *err) {
        if (err) {
            completion(nil, err);
            return;
        }
        NSString *token = [res[@"AccessToken"] isKindOfClass:[NSString class]] ? res[@"AccessToken"] : nil;
        if (token.length > 0) {
            M7Config *cfg = [M7Config shared];
            cfg.ip = ip;
            cfg.token = token;
            [cfg save];
            completion(token, nil);
        } else {
            NSError *e = [NSError errorWithDomain:kM7ErrorDomain code:401 userInfo:@{NSLocalizedDescriptionKey: @"Monitor did not return an AccessToken"}];
            completion(nil, e);
        }
    }];
}

#pragma mark - Wake-on-LAN & Auto-Discovery

- (void)sendWakeOnLAN {
    NSString *macStr = [[M7Config shared].mac stringByReplacingOccurrencesOfString:@":" withString:@""];
    if (macStr.length != 12) return;

    unsigned char macBytes[6];
    for (int i = 0; i < 6; i++) {
        unsigned int val = 0;
        NSScanner *sc = [NSScanner scannerWithString:[macStr substringWithRange:NSMakeRange(i * 2, 2)]];
        [sc scanHexInt:&val];
        macBytes[i] = (unsigned char)val;
    }

    unsigned char packet[102];
    memset(packet, 0xFF, 6);
    for (int i = 0; i < 16; i++) {
        memcpy(packet + 6 + i * 6, macBytes, 6);
    }

    int sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock < 0) return;
    int broadcast = 1;
    setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &broadcast, sizeof(broadcast));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(9);
    addr.sin_addr.s_addr = inet_addr("255.255.255.255");
    sendto(sock, packet, sizeof(packet), 0, (struct sockaddr *)&addr, sizeof(addr));
    close(sock);
}

- (nullable NSString *)localSubnetPrefix {
    struct ifaddrs *interfaces = NULL;
    NSString *prefix = nil;
    if (getifaddrs(&interfaces) == 0) {
        for (struct ifaddrs *ifa = interfaces; ifa != NULL; ifa = ifa->ifa_next) {
            if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
            NSString *name = [NSString stringWithUTF8String:ifa->ifa_name];
            if ([name hasPrefix:@"en"]) {
                char ipBuf[INET_ADDRSTRLEN];
                struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
                if (inet_ntop(AF_INET, &sin->sin_addr, ipBuf, sizeof(ipBuf))) {
                    NSString *ip = [NSString stringWithUTF8String:ipBuf];
                    NSArray *parts = [ip componentsSeparatedByString:@"."];
                    if (parts.count == 4 && ![ip hasPrefix:@"169.254."]) {
                        prefix = [NSString stringWithFormat:@"%@.%@.%@", parts[0], parts[1], parts[2]];
                        break;
                    }
                }
            }
        }
        freeifaddrs(interfaces);
    }
    return prefix;
}

- (void)discoverMonitorWithCompletion:(void (^)(NSString * _Nullable, NSString * _Nullable, NSString * _Nullable))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *prefix = [self localSubnetPrefix];
        if (!prefix) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, nil); });
            return;
        }

        NSString *targetMAC = [[M7Config shared].mac uppercaseString];
        dispatch_group_t group = dispatch_group_create();
        dispatch_semaphore_t concurrency = dispatch_semaphore_create(48);
        __block NSString *foundIP = nil;
        __block NSString *foundMAC = nil;
        __block NSString *foundName = nil;
        NSLock *lock = [[NSLock alloc] init];

        NSURLSessionConfiguration *sc = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        sc.timeoutIntervalForRequest = 0.8;
        sc.timeoutIntervalForResource = 1.0;
        NSURLSession *session = [NSURLSession sessionWithConfiguration:sc];

        for (int i = 1; i <= 254; i++) {
            [lock lock];
            BOOL alreadyFound = (foundIP != nil);
            [lock unlock];
            if (alreadyFound) break;

            dispatch_semaphore_wait(concurrency, DISPATCH_TIME_FOREVER);
            dispatch_group_enter(group);
            NSString *candidate = [NSString stringWithFormat:@"%@.%d", prefix, i];
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:8001/api/v2/", candidate]];

            [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                if (data && !err) {
                    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                    if ([json isKindOfClass:[NSDictionary class]]) {
                        NSDictionary *dev = [json[@"device"] isKindOfClass:[NSDictionary class]] ? json[@"device"] : @{};
                        NSString *mac = [[dev[@"wifiMac"] isKindOfClass:[NSString class]] ? dev[@"wifiMac"] : @"" uppercaseString];
                        NSString *name = [json[@"name"] isKindOfClass:[NSString class]] ? json[@"name"] : @"Samsung Smart Monitor";
                        NSString *model = [dev[@"modelName"] isKindOfClass:[NSString class]] ? dev[@"modelName"] : @"";
                        BOOL matches = (targetMAC.length > 0 && [mac isEqualToString:targetMAC]) ||
                                       [name rangeOfString:@"Monitor" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                       [model rangeOfString:@"M7" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                       [dev[@"OS"] isEqualToString:@"Tizen"];
                        if (matches) {
                            [lock lock];
                            if (!foundIP || (targetMAC.length > 0 && [mac isEqualToString:targetMAC])) {
                                foundIP = candidate;
                                foundMAC = mac.length > 0 ? mac : nil;
                                foundName = [name stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
                            }
                            [lock unlock];
                        }
                    }
                }
                dispatch_semaphore_signal(concurrency);
                dispatch_group_leave(group);
            }] resume];
        }

        dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC));
        [session invalidateAndCancel];

        dispatch_async(dispatch_get_main_queue(), ^{
            completion(foundIP, foundMAC, foundName);
        });
    });
}

@end
