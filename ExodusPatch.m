#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface EXBootstrap : NSObject
+ (void)installButton;
+ (void)setButtonVisible:(BOOL)visible;
@end

#pragma mark - Log

@interface EXLog : NSObject
+ (instancetype)shared;
@property (nonatomic, strong, readonly) NSArray<NSString *> *lines;
- (void)add:(NSString *)line;
@end

@implementation EXLog

+ (instancetype)shared {
    static EXLog *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[EXLog alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) { _lines = @[]; }
    return self;
}

- (void)add:(NSString *)line {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"HH:mm:ss";
    NSString *stamped = [NSString stringWithFormat:@"[%@] %@", [fmt stringFromDate:[NSDate date]], line];
    NSMutableArray *copy = [self.lines mutableCopy];
    [copy insertObject:stamped atIndex:0];
    if (copy.count > 200) [copy removeObjectsInRange:NSMakeRange(200, copy.count - 200)];
    _lines = copy;
}

@end

#pragma mark - Settings

@interface EXSettings : NSObject
+ (instancetype)shared;
@property (nonatomic) BOOL floatingButton;
@property (nonatomic, copy) NSString *apiBase;
@property (nonatomic, copy) NSString *solanaRPC;
@property (nonatomic) NSInteger refreshSeconds;
@property (nonatomic, copy) NSString *fiatCurrency;
@property (nonatomic) BOOL showFiat;
@property (nonatomic) BOOL autoRefresh;
@property (nonatomic, strong) NSMutableArray<NSString *> *chains;
@property (nonatomic, strong) NSMutableArray<NSString *> *wallets;
- (void)save;
- (void)reset;
@end

static NSString *const kEXDefaultsPrefix = @"ex.custom.";
static NSString *const kEXDefaultAPIBase = @"https://api.blockchair.com";
static NSString *const kEXDefaultSolanaRPC = @"https://api.mainnet-beta.solana.com";

@implementation EXSettings

+ (instancetype)shared {
    static EXSettings *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[EXSettings alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        _floatingButton = [d objectForKey:kEXDefaultsPrefix @"floatingButton"] ? [d boolForKey:kEXDefaultsPrefix @"floatingButton"] : YES;
        _apiBase = [d stringForKey:kEXDefaultsPrefix @"apiBase"] ?: kEXDefaultAPIBase;
        _solanaRPC = [d stringForKey:kEXDefaultsPrefix @"solanaRPC"] ?: kEXDefaultSolanaRPC;
        _refreshSeconds = [d objectForKey:kEXDefaultsPrefix @"refreshSeconds"] ? [d integerForKey:kEXDefaultsPrefix @"refreshSeconds"] : 300;
        _fiatCurrency = [d stringForKey:kEXDefaultsPrefix @"fiatCurrency"] ?: @"USD";
        _showFiat = [d objectForKey:kEXDefaultsPrefix @"showFiat"] ? [d boolForKey:kEXDefaultsPrefix @"showFiat"] : YES;
        _autoRefresh = [d objectForKey:kEXDefaultsPrefix @"autoRefresh"] ? [d boolForKey:kEXDefaultsPrefix @"autoRefresh"] : NO;
        NSArray *savedChains = [d arrayForKey:kEXDefaultsPrefix @"chains"];
        _chains = [savedChains mutableCopy] ?: [@[@"bitcoin", @"ethereum", @"litecoin", @"dogecoin", @"solana"] mutableCopy];
        NSArray *savedWallets = [d arrayForKey:kEXDefaultsPrefix @"wallets"];
        _wallets = [savedWallets mutableCopy] ?: [NSMutableArray array];
    }
    return self;
}

- (void)save {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:self.floatingButton forKey:kEXDefaultsPrefix @"floatingButton"];
    [d setObject:self.apiBase forKey:kEXDefaultsPrefix @"apiBase"];
    [d setObject:self.solanaRPC forKey:kEXDefaultsPrefix @"solanaRPC"];
    [d setInteger:self.refreshSeconds forKey:kEXDefaultsPrefix @"refreshSeconds"];
    [d setObject:self.fiatCurrency forKey:kEXDefaultsPrefix @"fiatCurrency"];
    [d setBool:self.showFiat forKey:kEXDefaultsPrefix @"showFiat"];
    [d setBool:self.autoRefresh forKey:kEXDefaultsPrefix @"autoRefresh"];
    [d setObject:[self.chains copy] forKey:kEXDefaultsPrefix @"chains"];
    [d setObject:[self.wallets copy] forKey:kEXDefaultsPrefix @"wallets"];
    [d synchronize];
    [[EXLog shared] add:@"Settings saved."];
}

- (void)reset {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    for (NSString *key in @[@"floatingButton", @"apiBase", @"solanaRPC", @"refreshSeconds",
                            @"fiatCurrency", @"showFiat", @"autoRefresh", @"chains", @"wallets"]) {
        [d removeObjectForKey:kEXDefaultsPrefix key];
    }
    [d synchronize];
    _floatingButton = YES;
    _apiBase = kEXDefaultAPIBase;
    _solanaRPC = kEXDefaultSolanaRPC;
    _refreshSeconds = 300;
    _fiatCurrency = @"USD";
    _showFiat = YES;
    _autoRefresh = NO;
    _chains = [@[@"bitcoin", @"ethereum", @"litecoin", @"dogecoin", @"solana"] mutableCopy];
    _wallets = [NSMutableArray array];
    [[EXLog shared] add:@"Settings reset to defaults."];
}

@end

#pragma mark - Models

@interface EXTransaction : NSObject
@property (nonatomic, copy) NSString *txid;
@property (nonatomic, strong) NSDate *date;
@property (nonatomic) double amount;
@property (nonatomic, copy) NSString *direction;
@property (nonatomic) double fee;
@property (nonatomic) NSInteger confirmations;
@end

@implementation EXTransaction
@end

@interface EXWallet : NSObject
@property (nonatomic, copy) NSString *address;
@property (nonatomic, copy) NSString *chain;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) double balance;
@property (nonatomic) NSInteger txCount;
@property (nonatomic, strong) NSDate *fetchedAt;
@property (nonatomic, strong) NSArray<EXTransaction *> *transactions;
@property (nonatomic, copy) NSString *lastError;
@end

@implementation EXWallet
@end

#pragma mark - Persistence

@interface EXWalletCache : NSObject
+ (NSArray<EXWallet *> *)load;
+ (void)store:(NSArray<EXWallet *> *)wallets;
@end

@implementation EXWalletCache

+ (NSURL *)fileURL {
    NSURL *support = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                             inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [support URLByAppendingPathComponent:@"ExodusCustom" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:dir withIntermediateDirectories:YES
                                      attributes:nil error:nil];
    return [dir URLByAppendingPathComponent:@"wallets.json"];
}

+ (NSArray<EXWallet *> *)load {
    NSData *data = [NSData dataWithContentsOfURL:[self fileURL]];
    if (!data) return @[];
    NSArray *items = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![items isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in items) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        EXWallet *w = [[EXWallet alloc] init];
        w.address = d[@"address"] ?: @"";
        w.chain = d[@"chain"] ?: @"bitcoin";
        w.label = d[@"label"] ?: w.address;
        w.balance = [d[@"balance"] doubleValue];
        w.txCount = [d[@"txCount"] integerValue];
        w.lastError = d[@"lastError"];
        w.fetchedAt = [NSDate dateWithTimeIntervalSince1970:[d[@"fetchedAt"] doubleValue]];
        NSMutableArray *txs = [NSMutableArray array];
        for (NSDictionary *td in (d[@"transactions"] ?: @[])) {
            EXTransaction *t = [[EXTransaction alloc] init];
            t.txid = td[@"txid"] ?: @"";
            t.date = [NSDate dateWithTimeIntervalSince1970:[td[@"date"] doubleValue]];
            t.amount = [td[@"amount"] doubleValue];
            t.direction = td[@"direction"] ?: @"IN";
            t.fee = [td[@"fee"] doubleValue];
            t.confirmations = [td[@"confirmations"] integerValue];
            [txs addObject:t];
        }
        w.transactions = txs;
        [out addObject:w];
    }
    return out;
}

+ (void)store:(NSArray<EXWallet *> *)wallets {
    NSMutableArray *items = [NSMutableArray array];
    for (EXWallet *w in wallets) {
        NSMutableArray *txs = [NSMutableArray array];
        for (EXTransaction *t in w.transactions) {
            [txs addObject:@{
                @"txid": t.txid ?: @"",
                @"date": @([t.date timeIntervalSince1970]),
                @"amount": @(t.amount),
                @"direction": t.direction ?: @"IN",
                @"fee": @(t.fee),
                @"confirmations": @(t.confirmations)
            }];
        }
        [items addObject:@{
            @"address": w.address ?: @"",
            @"chain": w.chain ?: @"bitcoin",
            @"label": w.label ?: w.address,
            @"balance": @(w.balance),
            @"txCount": @(w.txCount),
            @"lastError": w.lastError ?: @"",
            @"fetchedAt": @([w.fetchedAt timeIntervalSince1970]),
            @"transactions": txs
        }];
    }
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:items options:NSJSONWritingPrettyPrinted error:&err];
    if (!data) {
        [[EXLog shared] add:[NSString stringWithFormat:@"Cache write failed: %@", err.localizedDescription]];
        return;
    }
    [data writeToURL:[self fileURL] options:NSAtomicWrite error:&err];
    if (err) [[EXLog shared] add:[NSString stringWithFormat:@"Cache write failed: %@", err.localizedDescription]];
}

@end

#pragma mark - API Client

@interface EXAPIClient : NSObject
- (void)fetchWallet:(EXWallet *)wallet completion:(void (^)(EXWallet *result))completion;
@end

@implementation EXAPIClient

+ (double)divisorForChain:(NSString *)chain {
    if ([chain isEqualToString:@"ethereum"] || [chain isEqualToString:@"ethereum-classic"]) return 1e18;
    if ([chain isEqualToString:@"solana"]) return 1e9;
    return 1e8;
}

+ (NSString *)symbolForChain:(NSString *)chain {
    NSDictionary *map = @{
        @"bitcoin": @"BTC", @"ethereum": @"ETH", @"litecoin": @"LTC",
        @"dogecoin": @"DOGE", @"bitcoin-cash": @"BCH", @"dash": @"DASH",
        @"zcash": @"ZEC", @"ethereum-classic": @"ETC", @"solana": @"SOL"
    };
    return map[chain] ?: [chain uppercaseString];
}

- (NSURLRequest *)getRequest:(NSString *)urlString {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    req.timeoutInterval = 20.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    return req;
}

- (NSURLRequest *)postRequest:(NSString *)urlString body:(NSDictionary *)body {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 20.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return req;
}

- (void)jsonRequest:(NSURLRequest *)request completion:(void (^)(NSDictionary *json, NSError *error))completion {
    [[[NSURLSession sharedSession] dataTaskWithRequest:request
                                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (http && http.statusCode >= 400) {
            NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSError *httpError = [NSError errorWithDomain:@"EXAPI"
                                                     code:http.statusCode
                                                 userInfo:@{NSLocalizedDescriptionKey: [body substringToIndex:MIN(160, body.length)]}];
            completion(nil, httpError);
            return;
        }
        NSError *parseErr = nil;
        id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseErr];
        if (parseErr || ![parsed isKindOfClass:[NSDictionary class]]) {
            completion(nil, parseErr ?: [NSError errorWithDomain:@"EXAPI" code:2
                                                         userInfo:@{NSLocalizedDescriptionKey: @"Malformed JSON"}]);
            return;
        }
        completion(parsed, nil);
    }] resume];
}

- (void)fetchWallet:(EXWallet *)wallet completion:(void (^)(EXWallet *result))completion {
    if ([wallet.chain isEqualToString:@"solana"]) {
        [self fetchSolana:wallet completion:completion];
    } else {
        [self fetchBlockchair:wallet completion:completion];
    }
}

#pragma mark Blockchair

- (void)fetchBlockchair:(EXWallet *)wallet completion:(void (^)(EXWallet *result))completion {
    EXSettings *settings = [EXSettings shared];
    NSString *base = [settings.apiBase stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSString *addr = wallet.address ?: @"";
    NSString *url = [NSString stringWithFormat:@"%@/%@/dashboards/address/%@?transaction_details=true",
                     base, wallet.chain, addr];
    [[EXLog shared] add:[NSString stringWithFormat:@"GET %@", url]];

    [self jsonRequest:[self getRequest:url] completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            wallet.lastError = error.localizedDescription;
            [[EXLog shared] add:[NSString stringWithFormat:@"Blockchair error: %@", error.localizedDescription]];
            completion(wallet);
            return;
        }
        NSDictionary *data = json[@"data"];
        NSDictionary *entry = [data isKindOfClass:[NSDictionary class]] ? data[addr] : nil;
        if (!entry) {
            NSString *lower = [addr lowercaseString];
            entry = data[lower];
        }
        if (!entry && [data isKindOfClass:[NSDictionary class]] && [data count] == 1) {
            entry = [[data allValues] firstObject];
        }
        if (![entry isKindOfClass:[NSDictionary class]]) {
            wallet.lastError = @"Address not found or API returned no dashboard entry.";
            completion(wallet);
            return;
        }

        NSDictionary *addrInfo = entry[@"address"];
        double divisor = [EXAPIClient divisorForChain:wallet.chain];
        wallet.balance = [addrInfo[@"balance"] doubleValue] / divisor;
        wallet.txCount = [addrInfo[@"tx_count"] integerValue];
        wallet.fetchedAt = [NSDate date];
        wallet.lastError = nil;

        NSArray *txData = entry[@"transactions_data"];
        NSArray *txHashes = entry[@"transactions"];
        if ([txData isKindOfClass:[NSArray class]] && txData.count > 0) {
            wallet.transactions = [self parseBlockchairTransactions:txData address:addr divisor:divisor limit:50];
            completion(wallet);
            return;
        }
        if (![txHashes isKindOfClass:[NSArray class]] || txHashes.count == 0) {
            wallet.transactions = @[];
            completion(wallet);
            return;
        }
        [self fetchBlockchairTransactionDetails:base chain:wallet.chain
                                         wallet:wallet
                                         hashes:[txHashes subarrayWithRange:NSMakeRange(0, MIN(50, txHashes.count))]
                                        address:addr divisor:divisor completion:^{
            completion(wallet);
        }];
    }];
}

- (void)fetchBlockchairTransactionDetails:(NSString *)base
                                    chain:(NSString *)chain
                                   wallet:(EXWallet *)wallet
                                   hashes:(NSArray<NSString *> *)hashes
                                  address:(NSString *)address
                                 divisor:(double)divisor
                               completion:(void (^)(void))completion {
    NSString *joined = [hashes componentsJoinedByString:@"|"];
    NSString *encoded = [joined stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *url = [NSString stringWithFormat:@"%@/%@/transactions?q=hash(%@)&limit=50", base, chain, encoded];
    [[EXLog shared] add:[NSString stringWithFormat:@"GET transactions (%lu)", (unsigned long)hashes.count]];
    [self jsonRequest:[self getRequest:url] completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            wallet.lastError = error.localizedDescription;
            [[EXLog shared] add:[NSString stringWithFormat:@"Transaction detail error: %@", error.localizedDescription]];
            completion();
            return;
        }
        NSArray *rows = json[@"data"];
        if ([rows isKindOfClass:[NSArray class]]) {
            wallet.transactions = [self parseBlockchairTransactions:rows address:address divisor:divisor limit:50];
        } else {
            wallet.transactions = @[];
        }
        completion();
    }];
}

- (NSArray<EXTransaction *> *)parseBlockchairTransactions:(NSArray *)rows
                                                   address:(NSString *)address
                                                  divisor:(double)divisor
                                                    limit:(NSInteger)limit {
    NSMutableArray *out = [NSMutableArray array];
    NSDateFormatter *iso = [[NSDateFormatter alloc] init];
    iso.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
    iso.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];

    for (NSDictionary *tx in rows) {
        if (![tx isKindOfClass:[NSDictionary class]] || out.count >= limit) continue;
        EXTransaction *t = [[EXTransaction alloc] init];
        t.txid = tx[@"hash"] ?: tx[@"tx_hash"] ?: @"";
        NSString *dateStr = tx[@"time"] ?: tx[@"date"];
        t.date = dateStr ? [iso dateFromString:dateStr] : nil;
        t.confirmations = [tx[@"confirmations"] integerValue];
        t.fee = [tx[@"fee"] doubleValue] / divisor;

        NSArray *outputs = tx[@"outputs"];
        NSArray *inputs = tx[@"inputs"];
        if ([outputs isKindOfClass:[NSArray class]] || [inputs isKindOfClass:[NSArray class]]) {
            double incoming = 0, outgoing = 0;
            for (NSDictionary *o in (outputs ?: @[])) {
                if ([[o[@"recipient"] lowercaseString] isEqualToString:[address lowercaseString]]) {
                    incoming += [o[@"value"] doubleValue];
                }
            }
            for (NSDictionary *i in (inputs ?: @[])) {
                if ([[i[@"sender"] lowercaseString] isEqualToString:[address lowercaseString]]) {
                    outgoing += [i[@"value"] doubleValue];
                }
            }
            t.amount = (incoming - outgoing) / divisor;
            t.direction = t.amount >= 0 ? @"IN" : @"OUT";
        } else {
            t.amount = [tx[@"output_total"] doubleValue] / divisor;
            t.direction = @"IN";
        }
        [out addObject:t];
    }
    return out;
}

#pragma mark Solana

- (void)fetchSolana:(EXWallet *)wallet completion:(void (^)(EXWallet *result))completion {
    NSString *rpc = [EXSettings shared].solanaRPC;
    NSString *addr = wallet.address ?: @"";
    NSDictionary *balBody = @{
        @"jsonrpc": @"2.0", @"id": @1, @"method": @"getBalance", @"params": @[addr]
    };
    [[EXLog shared] add:[NSString stringWithFormat:@"POST %@ getBalance", rpc]];
    [self jsonRequest:[self postRequest:rpc body:balBody] completion:^(NSDictionary *balJson, NSError *balErr) {
        if (balErr) {
            wallet.lastError = balErr.localizedDescription;
            completion(wallet);
            return;
        }
        NSDictionary *balResult = balJson[@"result"];
        wallet.balance = [balResult[@"value"] doubleValue] / 1e9;
        wallet.fetchedAt = [NSDate date];
        wallet.lastError = nil;

        NSDictionary *sigBody = @{
            @"jsonrpc": @"2.0", @"id": @2, @"method": @"getSignaturesForAddress",
            @"params": @[addr, @{@"limit": @25}]
        };
        [self jsonRequest:[self postRequest:rpc body:sigBody] completion:^(NSDictionary *sigJson, NSError *sigErr) {
            if (sigErr) {
                wallet.lastError = sigErr.localizedDescription;
                completion(wallet);
                return;
            }
            NSArray *sigs = sigJson[@"result"];
            wallet.txCount = [sigs isKindOfClass:[NSArray class]] ? sigs.count : 0;
            if (![sigs isKindOfClass:[NSArray class]] || sigs.count == 0) {
                wallet.transactions = @[];
                completion(wallet);
                return;
            }
            [self fetchSolanaTransactionDetails:rpc wallet:wallet address:addr
                                      signatures:[sigs valueForKey:@"signature"]
                                           index:0 out:[NSMutableArray array] completion:^{
                completion(wallet);
            }];
        }];
    }];
}

- (void)fetchSolanaTransactionDetails:(NSString *)rpc
                               wallet:(EXWallet *)wallet
                              address:(NSString *)address
                           signatures:(NSArray<NSString *> *)signatures
                                index:(NSInteger)index
                                  out:(NSMutableArray<EXTransaction *> *)out
                           completion:(void (^)(void))completion {
    if (index >= signatures.count || out.count >= 25) {
        wallet.transactions = [out copy];
        completion();
        return;
    }
    NSDictionary *body = @{
        @"jsonrpc": @"2.0", @"id": @(index + 3), @"method": @"getTransaction",
        @"params": @[signatures[index], @{@"encoding": @"jsonParsed", @"maxSupportedTransactionVersion": @0}]
    };
    [self jsonRequest:[self postRequest:rpc body:body] completion:^(NSDictionary *json, NSError *error) {
        if (!error) {
            NSDictionary *result = json[@"result"];
            NSDictionary *meta = result[@"meta"];
            NSDictionary *tx = result[@"transaction"];
            NSArray *keys = tx[@"message"][@"accountKeys"];
            NSArray *pre = meta[@"preBalances"];
            NSArray *post = meta[@"postBalances"];
            EXTransaction *t = [[EXTransaction alloc] init];
            t.txid = signatures[index];
            t.fee = [meta[@"fee"] doubleValue] / 1e9;
            t.confirmations = 1;
            t.date = [NSDate dateWithTimeIntervalSince1970:[meta[@"blockTime"] doubleValue]];
            double delta = 0;
            for (NSUInteger i = 0; i < [pre count] && i < [post count]; i++) {
                id keyObj = i < [keys count] ? keys[i] : nil;
                NSString *keyStr = [keyObj isKindOfClass:[NSString class]] ? keyObj : keyObj[@"pubkey"];
                if ([keyStr isEqualToString:address]) {
                    delta = ([post[i] doubleValue] - [pre[i] doubleValue]) / 1e9;
                    break;
                }
            }
            t.amount = delta - (delta < 0 ? t.fee : 0);
            t.direction = delta >= 0 ? @"IN" : @"OUT";
            [out addObject:t];
        }
        [self fetchSolanaTransactionDetails:rpc wallet:wallet address:address signatures:signatures
                                      index:index + 1 out:out completion:completion];
    }];
}

@end

#pragma mark - Transaction Detail VC

@interface EXTxVC : UITableViewController
@property (nonatomic, strong) EXWallet *wallet;
@end

@implementation EXTxVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"%@ — %@",
                  [EXAPIClient symbolForChain:self.wallet.chain], self.wallet.label];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.08 alpha:1];
    self.tableView.tableFooterView = [UIView new];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"tx"];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.wallet.transactions.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"tx" forIndexPath:indexPath];
    EXTransaction *t = self.wallet.transactions[indexPath.row];
    cell.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1];
    cell.textLabel.textColor = [t.direction isEqualToString:@"IN"]
        ? [UIColor colorWithRed:0.40 green:0.82 blue:0.63 alpha:1]
        : [UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1];
    cell.textLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
    cell.textLabel.text = [NSString stringWithFormat:@"%@ %.6f %@",
                           [t.direction isEqualToString:@"IN"] ? @"+" : @"-",
                           fabs(t.amount), [EXAPIClient symbolForChain:self.wallet.chain]];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateStyle = NSDateFormatterShortStyle;
    fmt.timeStyle = NSDateFormatterShortStyle;
    NSString *when = t.date ? [fmt stringFromDate:t.date] : @"unknown time";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %ld conf",
                                 when, [t.txid substringToIndex:MIN(10, t.txid.length)],
                                 (long)t.confirmations];
    cell.detailTextLabel.textColor = [UIColor lightGrayColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    EXTransaction *t = self.wallet.transactions[indexPath.row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:t.txid
                                                                   message:[NSString stringWithFormat:@"Amount: %.8f %@\nFee: %.8f\nConfirmations: %ld",
                                                                            t.amount, [EXAPIClient symbolForChain:self.wallet.chain],
                                                                            t.fee, (long)t.confirmations]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Copy TXID" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = t.txid;
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

@end

#pragma mark - Wallets VC

@interface EXWalletsVC : UITableViewController <UITextFieldDelegate>
@property (nonatomic, strong) NSArray<EXWallet *> *wallets;
@property (nonatomic, strong) UITextField *addressField;
@property (nonatomic, strong) UITextField *chainField;
@property (nonatomic, strong) UIPickerView *chainPicker;
@property (nonatomic, strong) UIButton *loadButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
- (void)reloadData;
@end

@implementation EXWalletsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Custom Balances";
    self.tableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.08 alpha:1];
    self.tableView.tableFooterView = [UIView new];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"wallet"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                          target:self action:@selector(refreshAll)];
    [self buildHeader];
    [self reloadData];
}

- (void)buildHeader {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 226)];
    header.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1];
    CGFloat w = header.bounds.size.width - 32;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, w, 20)];
    title.text = @"WALLET LOGIN — PASTE AN ADDRESS";
    title.textColor = [UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1];
    title.font = [UIFont boldSystemFontOfSize:11];
    [header addSubview:title];

    self.chainPicker = [[UIPickerView alloc] initWithFrame:CGRectZero];
    self.chainPicker.dataSource = (id<UIPickerViewDataSource>)self;
    self.chainPicker.delegate = (id<UIPickerViewDelegate>)self;
    UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                           target:self action:@selector(chainDone)];
    toolbar.items = @[[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil], done];

    self.chainField = [[UITextField alloc] initWithFrame:CGRectMake(16, 40, 130, 40)];
    self.chainField.borderStyle = UITextBorderStyleRoundedRect;
    self.chainField.backgroundColor = [UIColor colorWithRed:0.16 green:0.18 blue:0.23 alpha:1];
    self.chainField.textColor = [UIColor whiteColor];
    self.chainField.text = [EXSettings shared].chains.firstObject ?: @"bitcoin";
    self.chainField.inputView = self.chainPicker;
    self.chainField.inputAccessoryView = toolbar;
    [header addSubview:self.chainField];

    self.addressField = [[UITextField alloc] initWithFrame:CGRectMake(156, 40, w - 140, 40)];
    self.addressField.borderStyle = UITextBorderStyleRoundedRect;
    self.addressField.backgroundColor = [UIColor colorWithRed:0.16 green:0.18 blue:0.23 alpha:1];
    self.addressField.textColor = [UIColor whiteColor];
    self.addressField.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Paste address"
                                                                              attributes:@{NSForegroundColorAttributeName: [UIColor grayColor]}];
    self.addressField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.addressField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.addressField.delegate = self;
    [header addSubview:self.addressField];

    self.loadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.loadButton.frame = CGRectMake(16, 92, w, 44);
    [self.loadButton setTitle:@"Load Balance & History" forState:UIControlStateNormal];
    [self.loadButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.loadButton.backgroundColor = [UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1];
    self.loadButton.layer.cornerRadius = 8;
    [self.loadButton addTarget:self action:@selector(loadAddress) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.loadButton];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.frame = CGRectMake(w - 24, 102, 24, 24);
    self.spinner.hidesWhenStopped = YES;
    [header addSubview:self.spinner];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, 148, w, 64)];
    hint.numberOfLines = 3;
    hint.text = @"Read-only lookup over public explorer APIs. No private keys, seed phrases, or signing are involved.";
    hint.textColor = [UIColor lightGrayColor];
    hint.font = [UIFont systemFontOfSize:12];
    [header addSubview:hint];

    self.tableView.tableHeaderView = header;
}

- (void)chainDone { [self.chainField resignFirstResponder]; }

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView { return 1; }

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    return [EXSettings shared].chains.count;
}

- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
    return [EXSettings shared].chains[row];
}

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    self.chainField.text = [EXSettings shared].chains[row];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self loadAddress];
    return YES;
}

- (void)loadAddress {
    NSString *addr = [self.addressField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *chain = self.chainField.text ?: @"bitcoin";
    if (addr.length < 8) {
        [self alert:@"Enter a valid public address."];
        return;
    }
    EXWallet *wallet = [[EXWallet alloc] init];
    wallet.address = addr;
    wallet.chain = chain;
    wallet.label = [NSString stringWithFormat:@"%@...%@", [addr substringToIndex:MIN(6, addr.length)],
                    [addr substringFromIndex:MAX(0, addr.length - 4)]];
    [self.spinner startAnimating];
    self.loadButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    [[[EXAPIClient alloc] init] fetchWallet:wallet completion:^(EXWallet *result) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [self.spinner stopAnimating];
            self.loadButton.enabled = YES;
            NSMutableArray *list = [self.wallets mutableCopy];
            NSInteger existing = [list indexOfObjectPassingTest:^BOOL(EXWallet *w, NSUInteger idx, BOOL *stop) {
                return [w.address isEqualToString:result.address] && [w.chain isEqualToString:result.chain];
            }];
            if (existing != NSNotFound) [list replaceObjectAtIndex:existing withObject:result];
            else [list insertObject:result atIndex:0];
            [EXWalletCache store:list];
            [self reloadData];
            if (result.lastError) [self alert:result.lastError];
            else [[EXLog shared] add:[NSString stringWithFormat:@"Loaded %@ %@: %.6f",
                                      result.chain, result.label, result.balance]];
        });
    }];
}

- (void)refreshAll {
    [self.spinner startAnimating];
    NSMutableArray *list = [self.wallets mutableCopy];
    dispatch_group_t group = dispatch_group_create();
    for (NSUInteger i = 0; i < list.count; i++) {
        dispatch_group_enter(group);
        EXWallet *w = list[i];
        [[[EXAPIClient alloc] init] fetchWallet:w completion:^(EXWallet *result) {
            list[i] = result;
            dispatch_group_leave(group);
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        [self.spinner stopAnimating];
        [EXWalletCache store:list];
        [self reloadData];
        [[EXLog shared] add:[NSString stringWithFormat:@"Refreshed %lu wallet(s).", (unsigned long)list.count]];
    });
}

- (void)reloadData {
    self.wallets = [EXWalletCache load];
    [self.tableView reloadData];
}

- (void)alert:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Custom Balances"
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.wallets.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    EXWallet *w = self.wallets[indexPath.row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"wallet" forIndexPath:indexPath];
    cell.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@", w.label, [EXAPIClient symbolForChain:w.chain]];
    cell.detailTextLabel.textColor = [UIColor colorWithRed:0.40 green:0.82 blue:0.63 alpha:1];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%.6f  (%ld tx)",
                                 w.balance, (long)w.transactions.count];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    EXTxVC *tx = [[EXTxVC alloc] initWithStyle:UITableViewStylePlain];
    tx.wallet = self.wallets[indexPath.row];
    [self.navigationController pushViewController:tx animated:YES];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
                                           forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *list = [self.wallets mutableCopy];
    [list removeObjectAtIndex:indexPath.row];
    [EXWalletCache store:list];
    [self reloadData];
}

@end

#pragma mark - Settings VC

@interface EXSettingsVC : UITableViewController <UITextFieldDelegate>
@property (nonatomic, strong) NSArray<NSString *> *allChains;
@end

@implementation EXSettingsVC

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _allChains = @[@"bitcoin", @"ethereum", @"litecoin", @"dogecoin",
                       @"bitcoin-cash", @"dash", @"zcash", @"solana"];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Balances Settings";
    self.tableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.08 alpha:1];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"setting"];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"Endpoints";
        case 1: return @"Display";
        case 2: return @"Enabled Chains";
        default: return @"Reset";
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 2;
        case 1: return 5;
        case 2: return self.allChains.count;
        default: return 1;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    EXSettings *s = [EXSettings shared];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"setting" forIndexPath:indexPath];
    cell.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor lightGrayColor];
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (indexPath.section == 0) {
        UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 215, 32)];
        field.borderStyle = UITextBorderStyleRoundedRect;
        field.textColor = [UIColor whiteColor];
        field.backgroundColor = [UIColor colorWithRed:0.16 green:0.18 blue:0.23 alpha:1];
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.delegate = self;
        field.tag = indexPath.row + 1;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Blockchair API";
            field.text = s.apiBase;
        } else {
            cell.textLabel.text = @"Solana RPC";
            field.text = s.solanaRPC;
        }
        cell.accessoryView = field;
        return cell;
    }

    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Floating EX button";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = s.floatingButton;
            [sw addTarget:self action:@selector(toggleFloating:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Auto refresh";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = s.autoRefresh;
            [sw addTarget:self action:@selector(toggleAutoRefresh:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Show fiat estimate";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = s.showFiat;
            [sw addTarget:self action:@selector(toggleFiat:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Refresh interval";
            UIStepper *step = [[UIStepper alloc] init];
            step.minimumValue = 60;
            step.maximumValue = 3600;
            step.stepValue = 60;
            step.value = s.refreshSeconds;
            [step addTarget:self action:@selector(changeInterval:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = step;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld s", (long)s.refreshSeconds];
        } else {
            cell.textLabel.text = @"Fiat currency";
            UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"USD", @"EUR", @"GBP"]];
            seg.selectedSegmentIndex = [@[@"USD", @"EUR", @"GBP"] indexOfObject:s.fiatCurrency];
            [seg addTarget:self action:@selector(changeCurrency:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = seg;
        }
        return cell;
    }

    if (indexPath.section == 2) {
        NSString *chain = self.allChains[indexPath.row];
        cell.textLabel.text = chain;
        if ([s.chains containsObject:chain]) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
        }
        return cell;
    }

    cell.textLabel.text = @"Reset All Custom Settings";
    cell.textLabel.textColor = [UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1];
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 2) {
        NSString *chain = self.allChains[indexPath.row];
        EXSettings *s = [EXSettings shared];
        if ([s.chains containsObject:chain]) {
            if (s.chains.count > 1) [s.chains removeObject:chain];
        } else {
            [s.chains addObject:chain];
        }
        [s save];
        [tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationNone];
    } else if (indexPath.section == 3) {
        [[EXSettings shared] reset];
        [tableView reloadData];
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    NSString *val = [textField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (val.length == 0) return;
    EXSettings *s = [EXSettings shared];
    if (textField.tag == 1) s.apiBase = val;
    if (textField.tag == 2) s.solanaRPC = val;
    [s save];
}

- (void)toggleFloating:(UISwitch *)sw {
    [EXSettings shared].floatingButton = sw.on;
    [[EXSettings shared] save];
    [EXBootstrap setButtonVisible:sw.on];
}

- (void)toggleFiat:(UISwitch *)sw {
    [EXSettings shared].showFiat = sw.on;
    [[EXSettings shared] save];
}

- (void)toggleAutoRefresh:(UISwitch *)sw {
    [EXSettings shared].autoRefresh = sw.on;
    [[EXSettings shared] save];
}

- (void)changeInterval:(UIStepper *)step {
    [EXSettings shared].refreshSeconds = (NSInteger)step.value;
    [[EXSettings shared] save];
    [self.tableView reloadData];
}

- (void)changeCurrency:(UISegmentedControl *)seg {
    [EXSettings shared].fiatCurrency = @[@"USD", @"EUR", @"GBP"][seg.selectedSegmentIndex];
    [[EXSettings shared] save];
}

@end

#pragma mark - Log VC

@interface EXLogVC : UITableViewController
@end

@implementation EXLogVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"API Log";
    self.tableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.08 alpha:1];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"log"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                          target:self action:@selector(refresh)];
}

- (void)refresh { [self.tableView reloadData]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [EXLog shared].lines.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"log" forIndexPath:indexPath];
    cell.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1];
    cell.textLabel.text = [EXLog shared].lines[indexPath.row];
    cell.textLabel.font = [UIFont systemFontOfSize:11];
    cell.textLabel.textColor = [UIColor lightGrayColor];
    cell.textLabel.numberOfLines = 2;
    return cell;
}

@end

#pragma mark - Root & Bootstrap

@interface EXRootVC : UITabBarController
- (void)setAssociatedTimer:(NSTimer *)timer;
@end

@implementation EXRootVC

- (void)viewDidLoad {
    [super viewDidLoad];
    EXWalletsVC *wallets = [[EXWalletsVC alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *nav1 = [[UINavigationController alloc] initWithRootViewController:wallets];
    nav1.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Balances" image:nil tag:0];

    EXSettingsVC *settings = [[EXSettingsVC alloc] init];
    UINavigationController *nav2 = [[UINavigationController alloc] initWithRootViewController:settings];
    nav2.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Settings" image:nil tag:1];

    EXLogVC *log = [[EXLogVC alloc] init];
    UINavigationController *nav3 = [[UINavigationController alloc] initWithRootViewController:log];
    nav3.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Log" image:nil tag:2];

    self.viewControllers = @[nav1, nav2, nav3];
    self.tabBar.tintColor = [UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1];

    if ([EXSettings shared].autoRefresh) {
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:[EXSettings shared].refreshSeconds
                                                         repeats:YES block:^(NSTimer *t) {
            [wallets refreshAll];
        }];
        [self setAssociatedTimer:timer];
    }
}

- (void)setAssociatedTimer:(NSTimer *)timer {
    objc_setAssociatedObject(self, @selector(setAssociatedTimer:), timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

@implementation EXBootstrap

+ (UIWindow *)activeWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                    if (w.isKeyWindow) return w;
                }
            }
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

+ (void)setButtonVisible:(BOOL)visible {
    UIWindow *win = [self activeWindow];
    UIButton *btn = [win viewWithTag:7767];
    if (visible) {
        [self installButton];
    } else if (btn) {
        [btn removeFromSuperview];
    }
}

+ (void)installButton {
    UIWindow *win = [self activeWindow];
    if (!win || ![[EXSettings shared] floatingButton] || [win viewWithTag:7767]) return;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.tag = 7767;
    btn.frame = CGRectMake(win.bounds.size.width - 58, win.bounds.size.height / 2 - 24, 46, 46);
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [btn setTitle:@"EX" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    btn.backgroundColor = [[UIColor colorWithRed:0.86 green:0.38 blue:0.19 alpha:1] colorWithAlphaComponent:0.92];
    btn.layer.cornerRadius = 23;
    btn.layer.shadowColor = [UIColor blackColor].CGColor;
    btn.layer.shadowOpacity = 0.45;
    btn.layer.shadowRadius = 6;
    [btn addTarget:self action:@selector(openPanel) forControlEvents:UIControlEventTouchUpInside];
    [win addSubview:btn];
    [[EXLog shared] add:@"Custom balances overlay installed."];
}

+ (void)openPanel {
    UIWindow *win = [self activeWindow];
    UIViewController *presenter = win.rootViewController;
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    if (!presenter) return;
    EXRootVC *root = [[EXRootVC alloc] init];
    root.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:root animated:YES completion:nil];
}

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onLaunch:)
                                                 name:UIApplicationDidFinishLaunchingNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onLaunch:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

+ (void)onLaunch:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self performSelector:@selector(installButton) withObject:nil afterDelay:1.5];
    });
}

@end
