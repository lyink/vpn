import 'package:flutter/widgets.dart';

/// All app text, English and Kiswahili side by side.
/// Read it with `context.s`.
class S {
  const S(this.sw);

  final bool sw;

  String _(String en, String swahili) => sw ? swahili : en;

  // Shared
  String get back => _('Back', 'Rudi');
  String get next => _('Next', 'Endelea');
  String get skip => _('Skip', 'Ruka');
  String get save => _('Save', 'Hifadhi');
  String get cancel => _('Cancel', 'Ghairi');
  String get tryAgain => _('Try again', 'Jaribu tena');
  String get demoData => _('Demo data', 'Data ya mfano');
  String get settings => _('Settings', 'Mipangilio');
  String get genericError => _('Something went wrong. Please try again.', 'Hitilafu imetokea. Tafadhali jaribu tena.');
  String get noInternet => _('No internet connection. Check your mobile data or Wi-Fi, then try again.',
      'Hakuna intaneti. Angalia data ya simu au Wi-Fi, kisha jaribu tena.');

  // Onboarding
  String get getStarted => _('Get Started', 'Anza Sasa');
  List<(String, String)> get onboarding => [
        (_('Secure Your Connection', 'Linda Muunganisho Wako'), _('Protect your online privacy.', 'Linda faragha yako mtandaoni.')),
        (_('Experience Fast Internet', 'Furahia Intaneti ya Kasi'), _('Connect to optimized global servers.', 'Unganisha kwenye seva bora duniani kote.')),
        (_('Connect Anywhere', 'Unganisha Popote'), _('Securely browse wherever you are.', 'Vinjari kwa usalama popote ulipo.')),
      ];

  // Sign in
  String get welcomeBack => _('Welcome back', 'Karibu tena');
  String get welcomeSub => _('Sign in to pick up where you left off.', 'Ingia ili uendelee ulipoishia.');
  String get createTitle => _('Create your account', 'Fungua akaunti yako');
  String get createSub => _('Use one account on all your devices.', 'Tumia akaunti moja kwenye vifaa vyako vyote.');
  String get codeTitle => _('Enter the code', 'Weka namba ya uthibitisho');
  String codeSub(String phone) => _('We sent a 6-digit code to $phone.', 'Tumetuma namba yenye tarakimu 6 kwa $phone.');
  String get codeLabel => _('6-digit code', 'Namba yenye tarakimu 6');
  String get resetTitle => _('Reset your password', 'Weka upya nenosiri');
  String get resetSub => _('Enter your email and we’ll send you a reset link.', 'Weka barua pepe yako, tutakutumia kiungo cha kuweka upya.');
  String get resetSent => _('If that email has an account, a reset link is on its way.', 'Kama barua pepe hiyo ina akaunti, kiungo kinakuja.');
  String get phone => _('Phone', 'Simu');
  String get email => _('Email', 'Barua pepe');
  String get phoneNumber => _('Phone number', 'Namba ya simu');
  String get emailAddress => _('Email address', 'Barua pepe');
  String get password => _('Password', 'Nenosiri');
  String get forgot => _('Forgot password?', 'Umesahau nenosiri?');
  String get fullName => _('Full name', 'Jina kamili');
  String get agree => _('I agree to the Terms and conditions and the Privacy policy.', 'Nakubali Vigezo na masharti pamoja na Sera ya faragha.');
  String get continueText => _('Continue', 'Endelea');
  String get createAccount => _('Create account', 'Fungua akaunti');
  String get verify => _('Verify', 'Thibitisha');
  String get sendLink => _('Send reset link', 'Tuma kiungo');
  String get or => _('or', 'au');
  String get google => _('Continue with Google', 'Endelea na Google');
  String get apple => _('Continue with Apple', 'Endelea na Apple');
  String get guest => _('Continue as guest', 'Endelea kama mgeni');
  String get newHere => _('New to NgaoVPN?', 'Mgeni NgaoVPN?');
  String get haveAccount => _('Have an account?', 'Una akaunti?');
  String get signIn => _('Sign in', 'Ingia');
  String resendIn(String time) => _('Didn’t get it? Send again in $time', 'Hujaipata? Tuma tena baada ya $time');
  String get resend => _('Send the code again', 'Tuma namba tena');
  String get badPhone => _('Enter 9 digits, such as 712 345 678.', 'Weka tarakimu 9, kama 712 345 678.');
  String get badEmail => _('Enter a full email address.', 'Weka barua pepe kamili.');
  String get badName => _('Enter your name.', 'Weka jina lako.');
  String get badPassword => _('Enter your password.', 'Weka nenosiri lako.');
  String get badCode => _('Enter all 6 digits.', 'Weka tarakimu zote 6.');
  String get mustAgree => _('Tick the box to continue.', 'Weka alama kwenye kisanduku ili uendelee.');
  String get googleFailed => _('Google sign-in didn’t work. Try again, or use another way to sign in.',
      'Kuingia kwa Google hakukufaulu. Jaribu tena, au tumia njia nyingine kuingia.');
  String get demoCode => _('Demo: any 6 digits work.', 'Mfano: tarakimu zozote 6 zinafaa.');

  // Home
  String get free => _('Free', 'Bure');
  String get connect => _('Connect', 'Unganisha');
  String get disconnect => _('Disconnect', 'Katisha Muunganisho');
  String get disconnected => _('Disconnected', 'Hujaunganishwa');
  String get connecting => _('Connecting', 'Inaunganisha');
  String get connected => _('Connected', 'Umeunganishwa');
  String get reconnecting => _('Reconnecting', 'Inaunganisha tena');
  String get offline => _('You’re offline', 'Huna intaneti');
  String get tapOnce => _('Tap once to connect', 'Gusa mara moja kuunganisha');
  String get securing => _('Securing your connection', 'Tunalinda muunganisho wako');
  String get paused => _('Signal dropped. Traffic is paused.', 'Mtandao umekatika. Data imesitishwa.');
  String get waiting => _('Waiting for a network', 'Inasubiri mtandao');
  String get download => _('Download', 'Kupakua');
  String get upload => _('Upload', 'Kupakia');
  String get session => _('Session', 'Kipindi');
  String get upgrade => _('Upgrade to Premium', 'Boresha Kifurushi');
  String get quick => _('Quick server selection', 'Chagua seva haraka');
  String get importedConfig => _('Imported configuration', 'Usanidi ulioingizwa');
  String get errPermission => _('NgaoVPN needs Android’s VPN permission to connect.', 'NgaoVPN inahitaji ruhusa ya VPN ya Android ili kuunganisha.');
  String get errNoReply => _('The server didn’t answer. Try another server.', 'Seva haijajibu. Jaribu seva nyingine.');
  String get errStopped => _('The VPN was turned off by your phone or another VPN app.', 'VPN imezimwa na simu yako au programu nyingine ya VPN.');
  String get errConfig => _('This VPN configuration isn’t valid.', 'Usanidi huu wa VPN si sahihi.');
  String get errUnsupported => _('Connecting isn’t supported on this device yet.', 'Kuunganisha bado hakutumiki kwenye kifaa hiki.');
  String get errPremiumEnded => _('Your Premium has ended, so this server disconnected you. Pick a free server or renew Premium.',
      'Premium yako imeisha, hivyo seva hii imekukatisha. Chagua seva ya bure au rudia Premium.');
  String get errLimitReached => _('You’ve used today’s free data, so the VPN disconnected. It starts again at midnight, or upgrade to Premium.',
      'Umetumia data ya bure ya leo, hivyo VPN imekatika. Itaanza tena saa sita usiku, au boresha upate Premium.');
  String get errRevoked => _('Another VPN app took over, or NgaoVPN’s VPN permission was removed. Tap Connect to use NgaoVPN again.',
      'Programu nyingine ya VPN imechukua nafasi, au ruhusa ya VPN ya NgaoVPN imeondolewa. Gusa Unganisha kutumia NgaoVPN tena.');

  /// [at] is like "peer:endpoint", from the WireGuard library.
  String configAt(String at) {
    final parts = at.split(':');
    const sections = {'interface': '[Interface]', 'peer': '[Peer]'};
    const keys = {
      'address': 'Address', 'allowed_ips': 'AllowedIPs', 'dns': 'DNS', 'endpoint': 'Endpoint',
      'excluded_applications': 'ExcludedApplications', 'included_applications': 'IncludedApplications',
      'listen_port': 'ListenPort', 'mtu': 'MTU', 'persistent_keepalive': 'PersistentKeepalive',
      'pre_shared_key': 'PresharedKey', 'private_key': 'PrivateKey', 'public_key': 'PublicKey',
    };
    final section = sections[parts.first];
    final key = parts.length > 1 ? keys[parts[1]] : null;
    if (section == null || key == null) return errConfig;
    return _('This VPN configuration isn’t valid. Check the $key line in $section.',
        'Usanidi huu wa VPN si sahihi. Angalia mstari wa $key kwenye $section.');
  }

  String get switching => _('Moved to another server', 'Imehamia seva nyingine');
  String get sessionEnded => _('You’ve been signed out. Please sign in again.', 'Umetolewa kwenye akaunti. Tafadhali ingia tena.');
  String get dataToday => _('Today’s data', 'Data ya leo');
  String ofLimit(String used, String limit) => _('$used of $limit', '$used kati ya $limit');
  String outOf(String limit) => _('of $limit', 'kati ya $limit');
  String get noLimit => _('No daily limit', 'Hakuna kikomo cha siku');
  String get limitReachedShort => _('Today’s free data is used up', 'Data ya bure ya leo imekwisha');

  // Servers
  String get selectServer => _('Select Server', 'Chagua Seva');
  String get searchServers => _('Search country or city', 'Tafuta nchi au jiji');
  String get fastest => _('Fastest server', 'Seva yenye kasi zaidi');
  String get fastestSub => _('We pick the quickest one for you', 'Tunakuchagulia yenye kasi zaidi');
  String get all => _('All', 'Zote');
  String get favourites => _('Favourites', 'Vipendwa');
  String get recommended => _('Recommended', 'Zinazopendekezwa');
  String get others => _('Other locations', 'Maeneo mengine');
  String get results => _('Results', 'Matokeo');
  String get noMatch => _('No servers match. Try another country or tab.', 'Hakuna seva iliyopatikana. Jaribu nchi au kichupo kingine.');
  String load(int percent) => _('Server load $percent%', 'Mzigo wa seva $percent%');
  String favourite(String name) => _('Favourite $name', 'Kipendwa $name');
  String get premiumOnly => _('Premium only', 'Premium pekee');

  // Statistics
  String get statistics => _('Statistics', 'Takwimu');
  String get connectedFor => _('Connected for', 'Muda wa muunganisho');
  String get minute => _('Minute', 'Dakika');
  String get hour => _('Hour', 'Saa');
  String get day => _('Day', 'Siku');
  String get now => _('Now', 'Sasa');
  String get minAgo => _('1 min ago', 'Dakika 1 iliyopita');
  String get hourAgo => _('1 hour ago', 'Saa 1 iliyopita');
  String get dayAgo => _('24 hours ago', 'Saa 24 zilizopita');
  String get chart => _('Download and upload speed history', 'Historia ya kasi ya kupakua na kupakia');
  String get chartEmpty => _('Connect to see your speed.', 'Unganisha uone kasi yako.');
  String get downloaded => _('Downloaded', 'Iliyopakuliwa');
  String get uploaded => _('Uploaded', 'Iliyopakiwa');
  String get usedToday => _('Used today', 'Matumizi ya leo');
  String get usedMonth => _('Used this month', 'Matumizi ya mwezi');
  String get onThisPhone => _('On this phone', 'Kwenye simu hii');
  String get details => _('Connection details', 'Maelezo ya muunganisho');
  String get protocol => _('Protocol', 'Itifaki');
  String get server => _('Server', 'Seva');
  String get vpnIp => _('VPN IP address', 'Anwani ya IP ya VPN');
  String get notConnected => _('Not connected', 'Hujaunganishwa');

  // Premium
  String get fullShield => _('Carry the full shield', 'Beba ngao kamili');
  List<String> get perks => [
        _('Unlimited data', 'Data bila kikomo'),
        _('Every premium server', 'Seva zote za Premium'),
        _('No ads', 'Bila matangazo'),
        _('Optimized connection speeds', 'Kasi iliyoboreshwa'),
      ];
  String get bestValue => _('Best value', 'Nafuu zaidi');
  String buyFor(String price) => _('Buy for TZS $price', 'Nunua kwa TZS $price');
  String subscribeFor(String price) => _('Subscribe for TZS $price', 'Jiunge kwa TZS $price');
  String get dayTerms => _('Lasts 24 hours and doesn’t renew.', 'Hudumu saa 24 na haijirudii.');
  String lastsTerms(int days) =>
      days == 1 ? dayTerms : _('Lasts $days days and doesn’t renew.', 'Hudumu siku $days na haijirudii.');
  String get oneTime => _('One-time pass', 'Malipo ya mara moja');
  String billed(String every) => _('Billed $every', 'Hulipwa $every');
  String perMonth(String price) => _('TZS $price a month', 'TZS $price kwa mwezi');
  String every(int days) => switch (days) {
        1 => _('every day', 'kila siku'),
        7 => _('every week', 'kila wiki'),
        30 || 31 => _('every month', 'kila mwezi'),
        365 || 366 => _('every year', 'kila mwaka'),
        _ => _('every $days days', 'kila siku $days'),
      };
  String get noPlans => _('No plans are on sale right now. Please check again later.',
      'Hakuna vifurushi vinavyouzwa kwa sasa. Tafadhali angalia tena baadaye.');
  String renewTerms(String price, String every) => _(
      'Renews at TZS $price $every until you cancel. Cancel at least 24 hours before the renewal date.',
      'Hujirudia kwa TZS $price $every hadi utakapositisha. Sitisha angalau saa 24 kabla ya tarehe ya malipo.');
  String get storePays => _('Payment is handled by Google Play or the App Store.', 'Malipo hufanywa kupitia Google Play au App Store.');
  String get manageSub => _('Manage subscription', 'Dhibiti usajili');
  String get restore => _('Restore purchases', 'Rejesha ununuzi');
  String get demoPaid => _('Demo: Premium is on. No payment was taken.', 'Mfano: Premium imewashwa. Hakuna malipo yaliyofanyika.');
  String get noBilling => _('Payments aren’t available yet.', 'Malipo bado hayapatikani.');

  // Settings
  String get vpnProtocol => _('VPN protocol', 'Itifaki ya VPN');
  String get wireguardNote => _('Fast and light on battery.', 'Ina kasi na haitumii betri nyingi.');
  String get protection => _('Protection', 'Ulinzi');
  String get killSwitch => _('Kill switch', 'Kizuizi cha dharura');
  String get killSwitchNote => _('Turn on “Block connections without VPN” in Android settings', 'Washa “Zuia miunganisho bila VPN” kwenye mipangilio ya Android');
  String get dnsLeak => _('DNS leak protection', 'Ulinzi wa uvujaji wa DNS');
  String get dnsLeakNote => _('Always on while connected', 'Imewashwa kila unapounganishwa');
  String get automatic => _('Automatic connection', 'Muunganisho wa otomatiki');
  String get autoServer => _('Automatic server', 'Seva ya otomatiki');
  String get autoServerNote => _('Always use the fastest one', 'Tumia yenye kasi zaidi kila wakati');
  String get publicWifi => _('Protect public Wi-Fi', 'Linda Wi-Fi ya umma');
  String get startup => _('Connect on startup', 'Unganisha simu ikiwashwa');
  String get notYet => _('Not available yet', 'Bado haipatikani');
  String get advanced => _('Advanced', 'Ya kina');
  String get split => _('Split tunneling', 'Chagua programu za VPN');
  String apps(int n) => _(n == 1 ? '1 app' : '$n apps', 'Programu $n');
  String get customDns => _('Custom DNS', 'DNS maalum');
  String get off => _('Off', 'Imezimwa');
  String get on => _('On', 'Imewashwa');
  String get importConfig => _('Import configuration', 'Ingiza usanidi');
  String get exportConfig => _('Export configuration', 'Hamisha usanidi');
  String get logs => _('Connection logs', 'Kumbukumbu za muunganisho');
  String get nextConnection => _('Changes apply the next time you connect.', 'Mabadiliko yataanza utakapounganisha tena.');

  String get splitNote => _('Covered apps use the VPN. Direct apps use your normal connection.', 'Programu zilizolindwa hutumia VPN. Nyingine hutumia mtandao wa kawaida.');
  String get covered => _('Covered', 'Inalindwa');
  String get direct => _('Direct', 'Kawaida');
  String get dnsHint => _('One or two addresses, separated by a comma. Leave empty to turn off.', 'Anwani moja au mbili, zitenganishe kwa koma. Acha wazi kuzima.');
  String get dnsBad => _('Enter valid IP addresses, such as 1.1.1.1', 'Weka anwani sahihi za IP, kama 1.1.1.1');
  String get importHint => _('Paste a WireGuard .conf here', 'Bandika faili ya WireGuard .conf hapa');
  String get importNote => _('Only use a configuration from someone you trust. Whoever runs that server can see which sites you reach.', 'Tumia usanidi kutoka kwa mtu unayemwamini. Mwenye seva hiyo anaweza kuona tovuti unazotembelea.');
  String get importBad => _('This isn’t a complete WireGuard configuration.', 'Huu si usanidi kamili wa WireGuard.');
  String get useThis => _('Save and use', 'Hifadhi na utumie');
  String get removeImport => _('Remove and use NgaoVPN servers', 'Ondoa na utumie seva za NgaoVPN');
  String get exportWarnTitle => _('Keep this private', 'Weka hii siri');
  String get exportWarn => _('The configuration holds your private key. Anyone who has it can use your VPN access.', 'Usanidi una ufunguo wako wa siri. Yeyote mwenye nao anaweza kutumia VPN yako.');
  String get copy => _('Copy', 'Nakili');
  String get copied => _('Copied', 'Imenakiliwa');
  String get exportNone => _('Connect once first, then export.', 'Unganisha mara moja kwanza, kisha hamisha.');
  String get logsNote => _('Kept on this phone only. Sites you visit are never listed.', 'Zipo kwenye simu hii pekee. Tovuti unazotembelea haziorodheshwi.');
  String get logsEmpty => _('No connections yet.', 'Bado hakuna muunganisho.');
  String get clear => _('Clear', 'Futa');

  // Profile
  String get profile => _('Profile', 'Wasifu');
  String get guestName => _('Guest', 'Mgeni');
  String get guestSub => _('Sign in to use other devices', 'Ingia ili utumie vifaa vingine');
  String get premiumPlan => _('Premium', 'Premium');
  String get freePlan => _('Free plan', 'Kifurushi cha bure');
  String expires(String date) => _('Expires $date', 'Inaisha $date');
  String get upsell => _('Upgrade for unlimited data', 'Boresha upate data bila kikomo');
  String get manage => _('Manage', 'Dhibiti');
  String get upgradeShort => _('Upgrade', 'Boresha');
  String get account => _('Account', 'Akaunti');
  String get devices => _('Manage devices', 'Dhibiti vifaa');
  String get payments => _('Payment history', 'Historia ya malipo');
  String get preferences => _('Preferences', 'Mapendeleo');
  String get language => _('Language', 'Lugha');
  String get appearance => _('Appearance', 'Mwonekano');
  String get dark => _('Dark', 'Giza');
  String get light => _('Light', 'Mwanga');
  String get helpLegal => _('Help and legal', 'Msaada na sheria');
  String get help => _('Help and support', 'Msaada');
  String get privacy => _('Privacy policy', 'Sera ya faragha');
  String get terms => _('Terms and conditions', 'Vigezo na masharti');
  String get logout => _('Log out', 'Toka');
  String get deleteAccount => _('Delete account', 'Futa akaunti');
  String get deleteWarn => _('This removes your account and can’t be undone. A store subscription must be cancelled separately.', 'Hii itafuta akaunti yako na haiwezi kurejeshwa. Usajili wa duka usitishwe kivyake.');
  String get thisPhone => _('This phone', 'Simu hii');
  String get noPayments => _('No payments yet.', 'Bado hakuna malipo.');
  String get paid => _('Paid', 'Imelipwa');
  String get refunded => _('Refunded', 'Imerejeshwa');
  String get devicesNote => _('Phones that have connected with your account. Removing one signs it out and ends its VPN access.',
      'Simu zilizounganishwa kwa akaunti yako. Ukiondoa moja, itatolewa na kupoteza VPN.');
  String phoneNumbered(int n) => _('Phone $n', 'Simu $n');
  String added(String date) => _('Added $date', 'Iliongezwa $date');
  String lastUsed(String date) => _('Last used $date', 'Ilitumika mwisho $date');
  String get remove => _('Remove', 'Ondoa');
  String get removeTitle => _('Remove this phone?', 'Ondoa simu hii?');
  String get removeWarn => _('It will be signed out and lose VPN access until someone signs in on it again.',
      'Itatolewa na kupoteza VPN hadi mtu aingie tena kwenye simu hiyo.');
  String get removed => _('Phone removed.', 'Simu imeondolewa.');
  String get noDevices => _('No phones yet. A phone shows here after it connects once.',
      'Bado hakuna simu. Simu huonekana hapa baada ya kuunganisha mara moja.');
  String get thisPhoneNote => _('To remove this phone, log out.', 'Kuondoa simu hii, toka kwenye akaunti.');
  String get pageMissing => _('This page isn’t ready yet. Please check again later.',
      'Ukurasa huu bado haujawa tayari. Tafadhali angalia tena baadaye.');

  // Tabs
  String get home => _('Home', 'Nyumbani');
  String get servers => _('Servers', 'Seva');

  String date(DateTime d) {
    const en = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    const swahili = ['Januari', 'Februari', 'Machi', 'Aprili', 'Mei', 'Juni', 'Julai', 'Agosti', 'Septemba', 'Oktoba', 'Novemba', 'Desemba'];
    return '${d.day} ${(sw ? swahili : en)[d.month - 1]} ${d.year}';
  }
}

extension NgaoStrings on BuildContext {
  S get s => S(Localizations.localeOf(this).languageCode == 'sw');
}
