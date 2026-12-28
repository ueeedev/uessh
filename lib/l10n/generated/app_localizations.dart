import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get save;

  /// No description provided for @ok.
  ///
  /// In zh, this message translates to:
  /// **'确定'**
  String get ok;

  /// No description provided for @close.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get close;

  /// No description provided for @show.
  ///
  /// In zh, this message translates to:
  /// **'显示'**
  String get show;

  /// No description provided for @hide.
  ///
  /// In zh, this message translates to:
  /// **'隐藏'**
  String get hide;

  /// No description provided for @edit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get edit;

  /// No description provided for @importAction.
  ///
  /// In zh, this message translates to:
  /// **'导入'**
  String get importAction;

  /// No description provided for @importFromFile.
  ///
  /// In zh, this message translates to:
  /// **'从文件导入'**
  String get importFromFile;

  /// No description provided for @back.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get back;

  /// No description provided for @copy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get copy;

  /// No description provided for @paste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴'**
  String get paste;

  /// No description provided for @clearTerminal.
  ///
  /// In zh, this message translates to:
  /// **'清屏'**
  String get clearTerminal;

  /// No description provided for @loading.
  ///
  /// In zh, this message translates to:
  /// **'加载中'**
  String get loading;

  /// No description provided for @navHosts.
  ///
  /// In zh, this message translates to:
  /// **'主机'**
  String get navHosts;

  /// No description provided for @navTerminal.
  ///
  /// In zh, this message translates to:
  /// **'终端'**
  String get navTerminal;

  /// No description provided for @navKeys.
  ///
  /// In zh, this message translates to:
  /// **'密钥'**
  String get navKeys;

  /// No description provided for @navSnippets.
  ///
  /// In zh, this message translates to:
  /// **'片段'**
  String get navSnippets;

  /// No description provided for @navForwarding.
  ///
  /// In zh, this message translates to:
  /// **'转发'**
  String get navForwarding;

  /// No description provided for @navSettings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get navSettings;

  /// No description provided for @discardChangesTitle.
  ///
  /// In zh, this message translates to:
  /// **'放弃未保存的修改？'**
  String get discardChangesTitle;

  /// No description provided for @discardChangesBody.
  ///
  /// In zh, this message translates to:
  /// **'关闭后，刚才填写的内容不会保存。'**
  String get discardChangesBody;

  /// No description provided for @keepEditing.
  ///
  /// In zh, this message translates to:
  /// **'继续编辑'**
  String get keepEditing;

  /// No description provided for @discardChanges.
  ///
  /// In zh, this message translates to:
  /// **'放弃修改'**
  String get discardChanges;

  /// No description provided for @searchHosts.
  ///
  /// In zh, this message translates to:
  /// **'搜索主机'**
  String get searchHosts;

  /// No description provided for @newHost.
  ///
  /// In zh, this message translates to:
  /// **'新建主机'**
  String get newHost;

  /// No description provided for @loadHostsFailed.
  ///
  /// In zh, this message translates to:
  /// **'读取主机列表失败'**
  String get loadHostsFailed;

  /// No description provided for @noHostsTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有主机'**
  String get noHostsTitle;

  /// No description provided for @noHostsMessage.
  ///
  /// In zh, this message translates to:
  /// **'添加一台服务器后，就可以从这里一键连接'**
  String get noHostsMessage;

  /// No description provided for @noMatchesTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的主机'**
  String get noMatchesTitle;

  /// No description provided for @noMatchesMessage.
  ///
  /// In zh, this message translates to:
  /// **'换个关键词试试'**
  String get noMatchesMessage;

  /// No description provided for @renameGroup.
  ///
  /// In zh, this message translates to:
  /// **'重命名分组'**
  String get renameGroup;

  /// No description provided for @deleteGroup.
  ///
  /// In zh, this message translates to:
  /// **'删除分组'**
  String get deleteGroup;

  /// No description provided for @deleteGroupTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除分组“{name}”？'**
  String deleteGroupTitle(String name);

  /// No description provided for @deleteGroupEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这个分组里没有主机。'**
  String get deleteGroupEmpty;

  /// No description provided for @deleteGroupBody.
  ///
  /// In zh, this message translates to:
  /// **'组内 {count} 台主机会移到“未分组”，主机本身不会被删除。'**
  String deleteGroupBody(int count);

  /// No description provided for @ungrouped.
  ///
  /// In zh, this message translates to:
  /// **'未分组'**
  String get ungrouped;

  /// No description provided for @groupActions.
  ///
  /// In zh, this message translates to:
  /// **'分组操作'**
  String get groupActions;

  /// No description provided for @emptyGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'这个分组还没有主机，编辑主机时可以把它放进来'**
  String get emptyGroupHint;

  /// No description provided for @groupNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入分组名称'**
  String get groupNameRequired;

  /// No description provided for @groupNameTaken.
  ///
  /// In zh, this message translates to:
  /// **'已经有同名的分组'**
  String get groupNameTaken;

  /// No description provided for @groupName.
  ///
  /// In zh, this message translates to:
  /// **'分组名称'**
  String get groupName;

  /// No description provided for @groupNameEmptyError.
  ///
  /// In zh, this message translates to:
  /// **'分组名称不能为空'**
  String get groupNameEmptyError;

  /// No description provided for @groupNameExistsError.
  ///
  /// In zh, this message translates to:
  /// **'已经有名为“{name}”的分组'**
  String groupNameExistsError(String name);

  /// No description provided for @reachUp.
  ///
  /// In zh, this message translates to:
  /// **'连通'**
  String get reachUp;

  /// No description provided for @reachUpLatency.
  ///
  /// In zh, this message translates to:
  /// **'连通 · {ms} ms'**
  String reachUpLatency(int ms);

  /// No description provided for @reachDown.
  ///
  /// In zh, this message translates to:
  /// **'不通'**
  String get reachDown;

  /// No description provided for @reachChecking.
  ///
  /// In zh, this message translates to:
  /// **'正在检测…'**
  String get reachChecking;

  /// No description provided for @editHost.
  ///
  /// In zh, this message translates to:
  /// **'编辑主机'**
  String get editHost;

  /// No description provided for @fieldName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get fieldName;

  /// No description provided for @hostNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：生产服务器（可选）'**
  String get hostNameHint;

  /// No description provided for @fieldAddress.
  ///
  /// In zh, this message translates to:
  /// **'地址'**
  String get fieldAddress;

  /// No description provided for @addressHint.
  ///
  /// In zh, this message translates to:
  /// **'IP 或域名'**
  String get addressHint;

  /// No description provided for @addressRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入地址'**
  String get addressRequired;

  /// No description provided for @fieldPort.
  ///
  /// In zh, this message translates to:
  /// **'端口'**
  String get fieldPort;

  /// No description provided for @fieldUsername.
  ///
  /// In zh, this message translates to:
  /// **'用户名'**
  String get fieldUsername;

  /// No description provided for @usernameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入用户名'**
  String get usernameRequired;

  /// No description provided for @authMethod.
  ///
  /// In zh, this message translates to:
  /// **'认证方式'**
  String get authMethod;

  /// No description provided for @authPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码'**
  String get authPassword;

  /// No description provided for @authKey.
  ///
  /// In zh, this message translates to:
  /// **'私钥'**
  String get authKey;

  /// No description provided for @passwordHelper.
  ///
  /// In zh, this message translates to:
  /// **'加密保存在 uessh 中；留空则每次连接时询问'**
  String get passwordHelper;

  /// No description provided for @fieldPassphrase.
  ///
  /// In zh, this message translates to:
  /// **'私钥口令'**
  String get fieldPassphrase;

  /// No description provided for @passphraseHelper.
  ///
  /// In zh, this message translates to:
  /// **'私钥没有加密就留空；加密了但留空则每次连接时询问'**
  String get passphraseHelper;

  /// No description provided for @saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String saveFailed(String error);

  /// No description provided for @deleteHostTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除 {name}？'**
  String deleteHostTitle(String name);

  /// No description provided for @deleteHostBody.
  ///
  /// In zh, this message translates to:
  /// **'主机信息和保存的密码、私钥会一起删除，无法恢复。'**
  String get deleteHostBody;

  /// No description provided for @keyRequired.
  ///
  /// In zh, this message translates to:
  /// **'请粘贴或导入私钥'**
  String get keyRequired;

  /// No description provided for @keyWrongPassphrase.
  ///
  /// In zh, this message translates to:
  /// **'私钥口令不正确'**
  String get keyWrongPassphrase;

  /// No description provided for @keyUnrecognized.
  ///
  /// In zh, this message translates to:
  /// **'无法识别私钥格式（支持 OpenSSH、PEM 格式的 RSA / ECDSA / Ed25519）'**
  String get keyUnrecognized;

  /// No description provided for @keyEmpty.
  ///
  /// In zh, this message translates to:
  /// **'私钥里没有找到密钥'**
  String get keyEmpty;

  /// No description provided for @newGroupName.
  ///
  /// In zh, this message translates to:
  /// **'新分组名称'**
  String get newGroupName;

  /// No description provided for @newGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：生产环境'**
  String get newGroupHint;

  /// No description provided for @group.
  ///
  /// In zh, this message translates to:
  /// **'分组'**
  String get group;

  /// No description provided for @newGroupPending.
  ///
  /// In zh, this message translates to:
  /// **'{name}（新）'**
  String newGroupPending(String name);

  /// No description provided for @addGroup.
  ///
  /// In zh, this message translates to:
  /// **'添加分组'**
  String get addGroup;

  /// No description provided for @cancelNewGroup.
  ///
  /// In zh, this message translates to:
  /// **'取消新建'**
  String get cancelNewGroup;

  /// No description provided for @newGroup.
  ///
  /// In zh, this message translates to:
  /// **'新建分组'**
  String get newGroup;

  /// No description provided for @savedKeysHint.
  ///
  /// In zh, this message translates to:
  /// **'提示：在“密钥”页保存常用私钥后，这里可以直接选用'**
  String get savedKeysHint;

  /// No description provided for @keyToUse.
  ///
  /// In zh, this message translates to:
  /// **'使用的密钥'**
  String get keyToUse;

  /// No description provided for @pasteKeyOption.
  ///
  /// In zh, this message translates to:
  /// **'直接粘贴私钥（仅用于这台主机）'**
  String get pasteKeyOption;

  /// No description provided for @addKey.
  ///
  /// In zh, this message translates to:
  /// **'添加密钥'**
  String get addKey;

  /// No description provided for @editKey.
  ///
  /// In zh, this message translates to:
  /// **'编辑密钥'**
  String get editKey;

  /// No description provided for @loadKeysFailed.
  ///
  /// In zh, this message translates to:
  /// **'读取密钥失败'**
  String get loadKeysFailed;

  /// No description provided for @noKeysTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有密钥'**
  String get noKeysTitle;

  /// No description provided for @noKeysMessage.
  ///
  /// In zh, this message translates to:
  /// **'添加 SSH 私钥后，新建主机时可以直接选用'**
  String get noKeysMessage;

  /// No description provided for @keyEncrypted.
  ///
  /// In zh, this message translates to:
  /// **'已加密'**
  String get keyEncrypted;

  /// No description provided for @deleteKeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除密钥“{name}”？'**
  String deleteKeyTitle(String name);

  /// No description provided for @deleteKeyBody.
  ///
  /// In zh, this message translates to:
  /// **'私钥和口令会从 uessh 中删除，无法恢复。'**
  String get deleteKeyBody;

  /// No description provided for @deleteKeyInUse.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 台主机正在使用这个密钥，删除后需要为它们重新选择密钥。私钥和口令无法恢复。'**
  String deleteKeyInUse(int count);

  /// No description provided for @publicKeyCopied.
  ///
  /// In zh, this message translates to:
  /// **'公钥已复制，可以粘贴到服务器的 ~/.ssh/authorized_keys'**
  String get publicKeyCopied;

  /// No description provided for @keyNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：工作笔记本'**
  String get keyNameHint;

  /// No description provided for @nameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入名称'**
  String get nameRequired;

  /// No description provided for @keyType.
  ///
  /// In zh, this message translates to:
  /// **'类型'**
  String get keyType;

  /// No description provided for @fingerprint.
  ///
  /// In zh, this message translates to:
  /// **'指纹'**
  String get fingerprint;

  /// No description provided for @copyPublicKey.
  ///
  /// In zh, this message translates to:
  /// **'复制公钥'**
  String get copyPublicKey;

  /// No description provided for @enterMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入主密码'**
  String get enterMasterPassword;

  /// No description provided for @wrongMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'主密码不正确'**
  String get wrongMasterPassword;

  /// No description provided for @lockedTitle.
  ///
  /// In zh, this message translates to:
  /// **'uessh 已锁定'**
  String get lockedTitle;

  /// No description provided for @lockedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'输入主密码解锁已保存的密码和私钥'**
  String get lockedSubtitle;

  /// No description provided for @masterPassword.
  ///
  /// In zh, this message translates to:
  /// **'主密码'**
  String get masterPassword;

  /// No description provided for @unlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁'**
  String get unlock;

  /// No description provided for @forgotMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'忘记主密码？'**
  String get forgotMasterPassword;

  /// No description provided for @resetVaultTitle.
  ///
  /// In zh, this message translates to:
  /// **'重置保险库？'**
  String get resetVaultTitle;

  /// No description provided for @resetVaultBody.
  ///
  /// In zh, this message translates to:
  /// **'主密码无法找回。重置会删除所有已保存的密码、私钥和口令，主机列表和分组会保留，之后需要重新填写登录信息。'**
  String get resetVaultBody;

  /// No description provided for @resetVaultConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除已保存的凭据并重置'**
  String get resetVaultConfirm;

  /// No description provided for @vaultLocked.
  ///
  /// In zh, this message translates to:
  /// **'保险库已锁定'**
  String get vaultLocked;

  /// No description provided for @minChars.
  ///
  /// In zh, this message translates to:
  /// **'至少 {count} 个字符'**
  String minChars(int count);

  /// No description provided for @setMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'设置主密码'**
  String get setMasterPassword;

  /// No description provided for @setMasterPasswordIntro.
  ///
  /// In zh, this message translates to:
  /// **'开启后，每次打开 uessh 需要输入一次主密码，才能使用已保存的密码和私钥。主密码无法找回，请务必记住。'**
  String get setMasterPasswordIntro;

  /// No description provided for @turnOn.
  ///
  /// In zh, this message translates to:
  /// **'开启'**
  String get turnOn;

  /// No description provided for @changeMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'修改主密码'**
  String get changeMasterPassword;

  /// No description provided for @change.
  ///
  /// In zh, this message translates to:
  /// **'修改'**
  String get change;

  /// No description provided for @turnOffMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'关闭主密码'**
  String get turnOffMasterPassword;

  /// No description provided for @turnOffIntro.
  ///
  /// In zh, this message translates to:
  /// **'关闭后，打开 uessh 不再需要输入主密码，凭据改用本机密钥加密保存。'**
  String get turnOffIntro;

  /// No description provided for @currentMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'当前主密码'**
  String get currentMasterPassword;

  /// No description provided for @enterCurrentMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入当前主密码'**
  String get enterCurrentMasterPassword;

  /// No description provided for @newMasterPassword.
  ///
  /// In zh, this message translates to:
  /// **'新主密码'**
  String get newMasterPassword;

  /// No description provided for @confirmPassword.
  ///
  /// In zh, this message translates to:
  /// **'再输入一次'**
  String get confirmPassword;

  /// No description provided for @passwordsDontMatch.
  ///
  /// In zh, this message translates to:
  /// **'两次输入不一致'**
  String get passwordsDontMatch;

  /// No description provided for @logCopied.
  ///
  /// In zh, this message translates to:
  /// **'日志已复制到剪贴板'**
  String get logCopied;

  /// No description provided for @log.
  ///
  /// In zh, this message translates to:
  /// **'日志'**
  String get log;

  /// No description provided for @warningsOnly.
  ///
  /// In zh, this message translates to:
  /// **'只看警告和错误'**
  String get warningsOnly;

  /// No description provided for @logCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条'**
  String logCount(int count);

  /// No description provided for @noLogs.
  ///
  /// In zh, this message translates to:
  /// **'暂无日志'**
  String get noLogs;

  /// No description provided for @logFile.
  ///
  /// In zh, this message translates to:
  /// **'日志文件：{path}'**
  String logFile(String path);

  /// No description provided for @clear.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get clear;

  /// No description provided for @copyAll.
  ///
  /// In zh, this message translates to:
  /// **'复制全部'**
  String get copyAll;

  /// No description provided for @checkOff.
  ///
  /// In zh, this message translates to:
  /// **'不启用'**
  String get checkOff;

  /// No description provided for @seconds.
  ///
  /// In zh, this message translates to:
  /// **'{n} 秒'**
  String seconds(int n);

  /// No description provided for @minutes.
  ///
  /// In zh, this message translates to:
  /// **'{n} 分钟'**
  String minutes(int n);

  /// No description provided for @appearance.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get appearance;

  /// No description provided for @uiFramework.
  ///
  /// In zh, this message translates to:
  /// **'界面框架'**
  String get uiFramework;

  /// No description provided for @uiFrameworkCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前使用 Material Design 3'**
  String get uiFrameworkCurrent;

  /// No description provided for @uiFrameworkRestart.
  ///
  /// In zh, this message translates to:
  /// **'完全退出并重新打开 uessh 后，所选界面才会生效。'**
  String get uiFrameworkRestart;

  /// No description provided for @theme.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get theme;

  /// No description provided for @themeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get themeDark;

  /// No description provided for @systemAccent.
  ///
  /// In zh, this message translates to:
  /// **'使用系统强调色'**
  String get systemAccent;

  /// No description provided for @systemAccentSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭后使用 uessh 默认配色'**
  String get systemAccentSubtitle;

  /// No description provided for @reachability.
  ///
  /// In zh, this message translates to:
  /// **'主机连通检测'**
  String get reachability;

  /// No description provided for @checkInterval.
  ///
  /// In zh, this message translates to:
  /// **'检测间隔'**
  String get checkInterval;

  /// No description provided for @checkIntervalOn.
  ///
  /// In zh, this message translates to:
  /// **'打开软件时检测一次，之后按这个间隔重复检测'**
  String get checkIntervalOn;

  /// No description provided for @checkIntervalOff.
  ///
  /// In zh, this message translates to:
  /// **'不检测主机连通状态，主机页也不显示状态点'**
  String get checkIntervalOff;

  /// No description provided for @checkMethod.
  ///
  /// In zh, this message translates to:
  /// **'检测方式'**
  String get checkMethod;

  /// No description provided for @checkMethodPing.
  ///
  /// In zh, this message translates to:
  /// **'发送 ping。部分云服务器的安全组会屏蔽 ping，这时会显示为不通'**
  String get checkMethodPing;

  /// No description provided for @checkMethodSsh.
  ///
  /// In zh, this message translates to:
  /// **'尝试连接主机的 SSH 端口，能反映是否可以 SSH 登录'**
  String get checkMethodSsh;

  /// No description provided for @sshPort.
  ///
  /// In zh, this message translates to:
  /// **'SSH 端口'**
  String get sshPort;

  /// No description provided for @security.
  ///
  /// In zh, this message translates to:
  /// **'安全'**
  String get security;

  /// No description provided for @diagnostics.
  ///
  /// In zh, this message translates to:
  /// **'诊断'**
  String get diagnostics;

  /// No description provided for @logSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'连接记录和错误信息，排查问题时使用'**
  String get logSubtitle;

  /// No description provided for @viewLog.
  ///
  /// In zh, this message translates to:
  /// **'查看日志'**
  String get viewLog;

  /// No description provided for @never.
  ///
  /// In zh, this message translates to:
  /// **'从不'**
  String get never;

  /// No description provided for @masterPasswordOn.
  ///
  /// In zh, this message translates to:
  /// **'已开启：打开 uessh 时需要输入主密码'**
  String get masterPasswordOn;

  /// No description provided for @masterPasswordOff.
  ///
  /// In zh, this message translates to:
  /// **'未开启：凭据用本机密钥加密保存，使用时无需输入密码'**
  String get masterPasswordOff;

  /// No description provided for @autoLock.
  ///
  /// In zh, this message translates to:
  /// **'自动锁定'**
  String get autoLock;

  /// No description provided for @autoLockSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'一段时间没有操作后自动锁定'**
  String get autoLockSubtitle;

  /// No description provided for @lockNow.
  ///
  /// In zh, this message translates to:
  /// **'立即锁定'**
  String get lockNow;

  /// No description provided for @language.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get language;

  /// No description provided for @languageSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'界面显示的语言'**
  String get languageSubtitle;

  /// No description provided for @forwardingTitle.
  ///
  /// In zh, this message translates to:
  /// **'端口转发'**
  String get forwardingTitle;

  /// No description provided for @noForwardsTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有转发规则'**
  String get noForwardsTitle;

  /// No description provided for @noForwardsMessage.
  ///
  /// In zh, this message translates to:
  /// **'支持本地、远程和动态（SOCKS）转发'**
  String get noForwardsMessage;

  /// No description provided for @snippetsTitle.
  ///
  /// In zh, this message translates to:
  /// **'代码片段'**
  String get snippetsTitle;

  /// No description provided for @noSnippetsTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有代码片段'**
  String get noSnippetsTitle;

  /// No description provided for @noSnippetsMessage.
  ///
  /// In zh, this message translates to:
  /// **'保存常用命令，在终端里一键发送'**
  String get noSnippetsMessage;

  /// No description provided for @info.
  ///
  /// In zh, this message translates to:
  /// **'信息'**
  String get info;

  /// No description provided for @infoTabBasic.
  ///
  /// In zh, this message translates to:
  /// **'基础信息'**
  String get infoTabBasic;

  /// No description provided for @infoTabPerformance.
  ///
  /// In zh, this message translates to:
  /// **'性能分析'**
  String get infoTabPerformance;

  /// No description provided for @infoTabDisks.
  ///
  /// In zh, this message translates to:
  /// **'磁盘分析'**
  String get infoTabDisks;

  /// No description provided for @infoTabProcesses.
  ///
  /// In zh, this message translates to:
  /// **'任务进程'**
  String get infoTabProcesses;

  /// No description provided for @infoRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新信息'**
  String get infoRefresh;

  /// No description provided for @infoRefreshFailed.
  ///
  /// In zh, this message translates to:
  /// **'刷新失败，正在显示上次采集的信息'**
  String get infoRefreshFailed;

  /// No description provided for @infoTotal.
  ///
  /// In zh, this message translates to:
  /// **'总计'**
  String get infoTotal;

  /// No description provided for @infoUsed.
  ///
  /// In zh, this message translates to:
  /// **'已用'**
  String get infoUsed;

  /// No description provided for @infoAvailable.
  ///
  /// In zh, this message translates to:
  /// **'可用'**
  String get infoAvailable;

  /// No description provided for @infoDevice.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get infoDevice;

  /// No description provided for @infoUsage.
  ///
  /// In zh, this message translates to:
  /// **'使用率'**
  String get infoUsage;

  /// No description provided for @infoProcessCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个进程'**
  String infoProcessCount(int count);

  /// No description provided for @infoProcessesHint.
  ///
  /// In zh, this message translates to:
  /// **'按 CPU 使用率排序，最多显示 50 个进程'**
  String get infoProcessesHint;

  /// No description provided for @closeInfoPanel.
  ///
  /// In zh, this message translates to:
  /// **'关闭信息栏'**
  String get closeInfoPanel;

  /// No description provided for @infoAfterConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接后显示服务器的系统信息'**
  String get infoAfterConnect;

  /// No description provided for @infoUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法获取系统信息'**
  String get infoUnavailable;

  /// No description provided for @sectionSystem.
  ///
  /// In zh, this message translates to:
  /// **'系统'**
  String get sectionSystem;

  /// No description provided for @hostname.
  ///
  /// In zh, this message translates to:
  /// **'主机名'**
  String get hostname;

  /// No description provided for @os.
  ///
  /// In zh, this message translates to:
  /// **'系统'**
  String get os;

  /// No description provided for @kernel.
  ///
  /// In zh, this message translates to:
  /// **'内核'**
  String get kernel;

  /// No description provided for @uptime.
  ///
  /// In zh, this message translates to:
  /// **'运行时间'**
  String get uptime;

  /// No description provided for @cpuCores.
  ///
  /// In zh, this message translates to:
  /// **'{n} 核'**
  String cpuCores(int n);

  /// No description provided for @load.
  ///
  /// In zh, this message translates to:
  /// **'负载'**
  String get load;

  /// No description provided for @resources.
  ///
  /// In zh, this message translates to:
  /// **'资源'**
  String get resources;

  /// No description provided for @calculating.
  ///
  /// In zh, this message translates to:
  /// **'计算中…'**
  String get calculating;

  /// No description provided for @memory.
  ///
  /// In zh, this message translates to:
  /// **'内存'**
  String get memory;

  /// No description provided for @diskRoot.
  ///
  /// In zh, this message translates to:
  /// **'磁盘 /'**
  String get diskRoot;

  /// No description provided for @statusConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接'**
  String get statusConnecting;

  /// No description provided for @statusConnected.
  ///
  /// In zh, this message translates to:
  /// **'已连接'**
  String get statusConnected;

  /// No description provided for @statusFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败'**
  String get statusFailed;

  /// No description provided for @statusClosed.
  ///
  /// In zh, this message translates to:
  /// **'已断开'**
  String get statusClosed;

  /// No description provided for @sectionConnection.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get sectionConnection;

  /// No description provided for @auth.
  ///
  /// In zh, this message translates to:
  /// **'认证'**
  String get auth;

  /// No description provided for @status.
  ///
  /// In zh, this message translates to:
  /// **'状态'**
  String get status;

  /// No description provided for @connectedFor.
  ///
  /// In zh, this message translates to:
  /// **'已连接'**
  String get connectedFor;

  /// No description provided for @latency.
  ///
  /// In zh, this message translates to:
  /// **'延迟'**
  String get latency;

  /// No description provided for @fetchingInfo.
  ///
  /// In zh, this message translates to:
  /// **'正在获取系统信息…'**
  String get fetchingInfo;

  /// No description provided for @durationDaysHours.
  ///
  /// In zh, this message translates to:
  /// **'{days} 天 {hours} 小时'**
  String durationDaysHours(int days, int hours);

  /// No description provided for @durationDays.
  ///
  /// In zh, this message translates to:
  /// **'{days} 天'**
  String durationDays(int days);

  /// No description provided for @durationHoursMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时 {minutes} 分钟'**
  String durationHoursMinutes(int hours, int minutes);

  /// No description provided for @durationHours.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时'**
  String durationHours(int hours);

  /// No description provided for @durationMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分钟'**
  String durationMinutes(int minutes);

  /// No description provided for @durationUnderMinute.
  ///
  /// In zh, this message translates to:
  /// **'不到 1 分钟'**
  String get durationUnderMinute;

  /// No description provided for @hostKeyChangedTitle.
  ///
  /// In zh, this message translates to:
  /// **'主机密钥已变化'**
  String get hostKeyChangedTitle;

  /// No description provided for @hostKeyNewTitle.
  ///
  /// In zh, this message translates to:
  /// **'首次连接这台主机'**
  String get hostKeyNewTitle;

  /// No description provided for @hostKeyChangedBody.
  ///
  /// In zh, this message translates to:
  /// **'{hostPort} 的主机密钥和上次不同。可能是服务器重装了系统，也可能有人在拦截连接。确认无误后再继续。'**
  String hostKeyChangedBody(String hostPort);

  /// No description provided for @hostKeyNewBody.
  ///
  /// In zh, this message translates to:
  /// **'无法确认 {hostPort} 的身份。请核对下面的指纹，确认是你的服务器后再继续。'**
  String hostKeyNewBody(String hostPort);

  /// No description provided for @previousFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'之前的指纹（{type}）'**
  String previousFingerprint(String type);

  /// No description provided for @currentFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'现在的指纹（{type}）'**
  String currentFingerprint(String type);

  /// No description provided for @trustAnyway.
  ///
  /// In zh, this message translates to:
  /// **'仍然信任'**
  String get trustAnyway;

  /// No description provided for @trustAndConnect.
  ///
  /// In zh, this message translates to:
  /// **'信任并连接'**
  String get trustAndConnect;

  /// No description provided for @noSessionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有打开的会话'**
  String get noSessionsTitle;

  /// No description provided for @noSessionsMessage.
  ///
  /// In zh, this message translates to:
  /// **'在“主机”里点一台服务器即可连接'**
  String get noSessionsMessage;

  /// No description provided for @hideInfoPanel.
  ///
  /// In zh, this message translates to:
  /// **'隐藏信息栏'**
  String get hideInfoPanel;

  /// No description provided for @showInfoPanel.
  ///
  /// In zh, this message translates to:
  /// **'显示信息栏'**
  String get showInfoPanel;

  /// No description provided for @closeTabTitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭标签页？'**
  String get closeTabTitle;

  /// No description provided for @closeTabBody.
  ///
  /// In zh, this message translates to:
  /// **'与 {name} 的 SSH 连接会断开，终端里的内容不会保留。'**
  String closeTabBody(String name);

  /// No description provided for @connectionClosed.
  ///
  /// In zh, this message translates to:
  /// **'连接已关闭'**
  String get connectionClosed;

  /// No description provided for @reconnect.
  ///
  /// In zh, this message translates to:
  /// **'重新连接'**
  String get reconnect;

  /// No description provided for @connectingTo.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 {target} …'**
  String connectingTo(String target);

  /// No description provided for @keyDeletedError.
  ///
  /// In zh, this message translates to:
  /// **'这台主机使用的密钥已被删除，请编辑主机重新选择密钥'**
  String get keyDeletedError;

  /// No description provided for @noKeyError.
  ///
  /// In zh, this message translates to:
  /// **'这台主机没有保存私钥，请先编辑主机并导入私钥'**
  String get noKeyError;

  /// No description provided for @enterKeyPassphrase.
  ///
  /// In zh, this message translates to:
  /// **'输入私钥口令'**
  String get enterKeyPassphrase;

  /// No description provided for @keyIsEncrypted.
  ///
  /// In zh, this message translates to:
  /// **'{name} 的私钥已加密'**
  String keyIsEncrypted(String name);

  /// No description provided for @loginCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消登录'**
  String get loginCancelled;

  /// No description provided for @enterPassword.
  ///
  /// In zh, this message translates to:
  /// **'输入密码'**
  String get enterPassword;

  /// No description provided for @loginTo.
  ///
  /// In zh, this message translates to:
  /// **'登录 {target}'**
  String loginTo(String target);

  /// No description provided for @serverVerification.
  ///
  /// In zh, this message translates to:
  /// **'服务器验证'**
  String get serverVerification;

  /// No description provided for @connectionClosedMarker.
  ///
  /// In zh, this message translates to:
  /// **'[连接已关闭]'**
  String get connectionClosedMarker;

  /// No description provided for @cannotConnect.
  ///
  /// In zh, this message translates to:
  /// **'无法连接到 {address}（{reason}）'**
  String cannotConnect(String address, String reason);

  /// No description provided for @connectTimeout.
  ///
  /// In zh, this message translates to:
  /// **'连接 {address} 超时'**
  String connectTimeout(String address);

  /// No description provided for @authFailed.
  ///
  /// In zh, this message translates to:
  /// **'认证失败：用户名、密码或密钥不正确'**
  String get authFailed;

  /// No description provided for @hostKeyRejected.
  ///
  /// In zh, this message translates to:
  /// **'主机密钥未被信任，已断开连接'**
  String get hostKeyRejected;

  /// No description provided for @keyFormatShort.
  ///
  /// In zh, this message translates to:
  /// **'无法识别私钥格式'**
  String get keyFormatShort;

  /// No description provided for @sshError.
  ///
  /// In zh, this message translates to:
  /// **'SSH 错误：{error}'**
  String sshError(String error);

  /// No description provided for @connectFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败：{error}'**
  String connectFailed(String error);

  /// No description provided for @appLanguageZh.
  ///
  /// In zh, this message translates to:
  /// **'简体中文'**
  String get appLanguageZh;

  /// No description provided for @appLanguageEn.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get appLanguageEn;

  /// No description provided for @newSession.
  ///
  /// In zh, this message translates to:
  /// **'新建窗口'**
  String get newSession;

  /// No description provided for @pickHostTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择要连接的主机'**
  String get pickHostTitle;

  /// No description provided for @goAddHost.
  ///
  /// In zh, this message translates to:
  /// **'去添加主机'**
  String get goAddHost;

  /// No description provided for @pickHostHint.
  ///
  /// In zh, this message translates to:
  /// **'↑↓ 选择，回车打开'**
  String get pickHostHint;

  /// No description provided for @overviewTotal.
  ///
  /// In zh, this message translates to:
  /// **'主机总数'**
  String get overviewTotal;

  /// No description provided for @overviewGroups.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个分组'**
  String overviewGroups(int count);

  /// No description provided for @overviewOnline.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get overviewOnline;

  /// No description provided for @overviewLost.
  ///
  /// In zh, this message translates to:
  /// **'失联'**
  String get overviewLost;

  /// No description provided for @overviewChecksOff.
  ///
  /// In zh, this message translates to:
  /// **'检测已关闭'**
  String get overviewChecksOff;

  /// No description provided for @overviewLastConnected.
  ///
  /// In zh, this message translates to:
  /// **'上次连接'**
  String get overviewLastConnected;

  /// No description provided for @overviewNoRecent.
  ///
  /// In zh, this message translates to:
  /// **'还没有连接过主机'**
  String get overviewNoRecent;

  /// No description provided for @connect.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get connect;

  /// No description provided for @timeJustNow.
  ///
  /// In zh, this message translates to:
  /// **'刚刚'**
  String get timeJustNow;

  /// No description provided for @timeMinutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{n} 分钟前'**
  String timeMinutesAgo(int n);

  /// No description provided for @timeHoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{n} 小时前'**
  String timeHoursAgo(int n);

  /// No description provided for @timeDaysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{n} 天前'**
  String timeDaysAgo(int n);

  /// No description provided for @showHostOverview.
  ///
  /// In zh, this message translates to:
  /// **'显示主机概览'**
  String get showHostOverview;

  /// No description provided for @showHostOverviewSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在主机页顶部显示主机数量、在线情况和上次连接'**
  String get showHostOverviewSubtitle;

  /// No description provided for @hostIcon.
  ///
  /// In zh, this message translates to:
  /// **'图标'**
  String get hostIcon;

  /// No description provided for @iconLetter.
  ///
  /// In zh, this message translates to:
  /// **'字母'**
  String get iconLetter;

  /// No description provided for @iconSymbol.
  ///
  /// In zh, this message translates to:
  /// **'图标'**
  String get iconSymbol;

  /// No description provided for @iconFlag.
  ///
  /// In zh, this message translates to:
  /// **'国旗'**
  String get iconFlag;

  /// No description provided for @iconColorAuto.
  ///
  /// In zh, this message translates to:
  /// **'跟随主题色'**
  String get iconColorAuto;

  /// No description provided for @iconFlagHint.
  ///
  /// In zh, this message translates to:
  /// **'按主机 IP 查询所在国家/地区并显示国旗（IP 会发送给 ipwho.is）。查不到时（如内网地址）显示首字母。'**
  String get iconFlagHint;

  /// No description provided for @moreSettings.
  ///
  /// In zh, this message translates to:
  /// **'更多设置'**
  String get moreSettings;

  /// No description provided for @lessSettings.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get lessSettings;

  /// No description provided for @trayShow.
  ///
  /// In zh, this message translates to:
  /// **'显示 uessh'**
  String get trayShow;

  /// No description provided for @trayQuickConnect.
  ///
  /// In zh, this message translates to:
  /// **'快速连接'**
  String get trayQuickConnect;

  /// No description provided for @trayQuit.
  ///
  /// In zh, this message translates to:
  /// **'退出 uessh'**
  String get trayQuit;

  /// No description provided for @runInBackground.
  ///
  /// In zh, this message translates to:
  /// **'后台常驻'**
  String get runInBackground;

  /// No description provided for @runInBackgroundSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在菜单栏或任务栏显示图标；关闭窗口后继续在后台运行，SSH 连接不会断开'**
  String get runInBackgroundSubtitle;

  /// No description provided for @general.
  ///
  /// In zh, this message translates to:
  /// **'通用'**
  String get general;

  /// No description provided for @aiAssistant.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手'**
  String get aiAssistant;

  /// No description provided for @aiShowPanel.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手'**
  String get aiShowPanel;

  /// No description provided for @aiHidePanel.
  ///
  /// In zh, this message translates to:
  /// **'隐藏 AI 助手'**
  String get aiHidePanel;

  /// No description provided for @aiClosePanel.
  ///
  /// In zh, this message translates to:
  /// **'关闭 AI 助手'**
  String get aiClosePanel;

  /// No description provided for @aiNewChat.
  ///
  /// In zh, this message translates to:
  /// **'新对话'**
  String get aiNewChat;

  /// No description provided for @aiSetupTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有配置 AI 供应商'**
  String get aiSetupTitle;

  /// No description provided for @aiSetupBody.
  ///
  /// In zh, this message translates to:
  /// **'在设置里填入 API Key 后即可使用。支持 Claude、ChatGPT、DeepSeek、Gemini、Grok 和自定义接口。'**
  String get aiSetupBody;

  /// No description provided for @aiOpenSettings.
  ///
  /// In zh, this message translates to:
  /// **'前往设置'**
  String get aiOpenSettings;

  /// No description provided for @aiInputHint.
  ///
  /// In zh, this message translates to:
  /// **'输入问题，Enter 发送，Shift+Enter 换行'**
  String get aiInputHint;

  /// No description provided for @aiPickModel.
  ///
  /// In zh, this message translates to:
  /// **'选择模型'**
  String get aiPickModel;

  /// No description provided for @aiLoadingModels.
  ///
  /// In zh, this message translates to:
  /// **'正在加载模型…'**
  String get aiLoadingModels;

  /// No description provided for @aiModelsFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法获取模型列表'**
  String get aiModelsFailed;

  /// No description provided for @aiNoModels.
  ///
  /// In zh, this message translates to:
  /// **'没有可用模型'**
  String get aiNoModels;

  /// No description provided for @aiRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get aiRetry;

  /// No description provided for @aiManageProviders.
  ///
  /// In zh, this message translates to:
  /// **'管理 AI 供应商…'**
  String get aiManageProviders;

  /// No description provided for @aiAttachOn.
  ///
  /// In zh, this message translates to:
  /// **'附带终端输出：开（最近 80 行）'**
  String get aiAttachOn;

  /// No description provided for @aiAttachOff.
  ///
  /// In zh, this message translates to:
  /// **'附带终端输出：关'**
  String get aiAttachOff;

  /// No description provided for @aiSend.
  ///
  /// In zh, this message translates to:
  /// **'发送'**
  String get aiSend;

  /// No description provided for @aiStop.
  ///
  /// In zh, this message translates to:
  /// **'停止'**
  String get aiStop;

  /// No description provided for @aiCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get aiCopied;

  /// No description provided for @aiPasteToTerminal.
  ///
  /// In zh, this message translates to:
  /// **'粘贴到终端（不会执行）'**
  String get aiPasteToTerminal;

  /// No description provided for @aiReasoning.
  ///
  /// In zh, this message translates to:
  /// **'思考过程'**
  String get aiReasoning;

  /// No description provided for @aiRefused.
  ///
  /// In zh, this message translates to:
  /// **'模型拒绝回答这个问题。'**
  String get aiRefused;

  /// No description provided for @aiTruncated.
  ///
  /// In zh, this message translates to:
  /// **'回答过长，已被截断。'**
  String get aiTruncated;

  /// No description provided for @aiNoKey.
  ///
  /// In zh, this message translates to:
  /// **'这个供应商还没有 API Key'**
  String get aiNoKey;

  /// No description provided for @aiWithTerminal.
  ///
  /// In zh, this message translates to:
  /// **'已附带终端输出'**
  String get aiWithTerminal;

  /// No description provided for @aiStopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止'**
  String get aiStopped;

  /// No description provided for @aiSection.
  ///
  /// In zh, this message translates to:
  /// **'AI 助手'**
  String get aiSection;

  /// No description provided for @aiProviderConfigured.
  ///
  /// In zh, this message translates to:
  /// **'已配置'**
  String get aiProviderConfigured;

  /// No description provided for @aiProviderNotConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置'**
  String get aiProviderNotConfigured;

  /// No description provided for @aiAddCustom.
  ///
  /// In zh, this message translates to:
  /// **'添加自定义供应商'**
  String get aiAddCustom;

  /// No description provided for @aiCustomProvider.
  ///
  /// In zh, this message translates to:
  /// **'自定义供应商'**
  String get aiCustomProvider;

  /// No description provided for @aiApiKey.
  ///
  /// In zh, this message translates to:
  /// **'API Key'**
  String get aiApiKey;

  /// No description provided for @aiApiKeyKeep.
  ///
  /// In zh, this message translates to:
  /// **'已保存；留空则保持不变'**
  String get aiApiKeyKeep;

  /// No description provided for @aiGetKey.
  ///
  /// In zh, this message translates to:
  /// **'获取 API Key'**
  String get aiGetKey;

  /// No description provided for @aiBaseUrl.
  ///
  /// In zh, this message translates to:
  /// **'接口地址'**
  String get aiBaseUrl;

  /// No description provided for @aiBaseUrlRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入接口地址'**
  String get aiBaseUrlRequired;

  /// No description provided for @aiBaseUrlInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入以 http:// 或 https:// 开头的地址'**
  String get aiBaseUrlInvalid;

  /// No description provided for @aiProviderName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get aiProviderName;

  /// No description provided for @aiNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入名称'**
  String get aiNameRequired;

  /// No description provided for @aiProtocol.
  ///
  /// In zh, this message translates to:
  /// **'接口格式'**
  String get aiProtocol;

  /// No description provided for @aiProtocolOpenai.
  ///
  /// In zh, this message translates to:
  /// **'OpenAI 兼容'**
  String get aiProtocolOpenai;

  /// No description provided for @aiProtocolAnthropic.
  ///
  /// In zh, this message translates to:
  /// **'Anthropic'**
  String get aiProtocolAnthropic;

  /// No description provided for @aiExtraModels.
  ///
  /// In zh, this message translates to:
  /// **'额外模型'**
  String get aiExtraModels;

  /// No description provided for @aiExtraModelsHelper.
  ///
  /// In zh, this message translates to:
  /// **'接口不提供模型列表时，在这里填写模型 ID，用逗号分隔'**
  String get aiExtraModelsHelper;

  /// No description provided for @aiTest.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get aiTest;

  /// No description provided for @aiTesting.
  ///
  /// In zh, this message translates to:
  /// **'正在测试…'**
  String get aiTesting;

  /// No description provided for @aiKeyStored.
  ///
  /// In zh, this message translates to:
  /// **'API Key 加密保存在本机保险库里，不会写入配置文件。'**
  String get aiKeyStored;

  /// No description provided for @aiRemoveProvider.
  ///
  /// In zh, this message translates to:
  /// **'移除'**
  String get aiRemoveProvider;

  /// No description provided for @aiRemoveTitle.
  ///
  /// In zh, this message translates to:
  /// **'移除这个供应商？'**
  String get aiRemoveTitle;

  /// No description provided for @aiRemoveBody.
  ///
  /// In zh, this message translates to:
  /// **'会删除它的 API Key 和设置。'**
  String get aiRemoveBody;

  /// No description provided for @aiKeyRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入 API Key'**
  String get aiKeyRequired;

  /// No description provided for @aiBaseUrlDefault.
  ///
  /// In zh, this message translates to:
  /// **'留空使用默认地址：{url}'**
  String aiBaseUrlDefault(String url);

  /// No description provided for @aiTestOk.
  ///
  /// In zh, this message translates to:
  /// **'连接成功，可用模型 {count} 个'**
  String aiTestOk(int count);

  /// No description provided for @aiTestFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败：{error}'**
  String aiTestFailed(String error);

  /// No description provided for @aiToolRun.
  ///
  /// In zh, this message translates to:
  /// **'执行命令'**
  String get aiToolRun;

  /// No description provided for @aiToolReadTerminal.
  ///
  /// In zh, this message translates to:
  /// **'读取终端'**
  String get aiToolReadTerminal;

  /// No description provided for @aiToolWaiting.
  ///
  /// In zh, this message translates to:
  /// **'等待你允许'**
  String get aiToolWaiting;

  /// No description provided for @aiToolRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get aiToolRunning;

  /// No description provided for @aiToolDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get aiToolDone;

  /// No description provided for @aiToolDenied.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝'**
  String get aiToolDenied;

  /// No description provided for @aiToolFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get aiToolFailed;

  /// No description provided for @aiToolMayChange.
  ///
  /// In zh, this message translates to:
  /// **'这条命令可能会修改服务器，你允许后才会执行。'**
  String get aiToolMayChange;

  /// No description provided for @aiToolAskAll.
  ///
  /// In zh, this message translates to:
  /// **'按当前设置，每条命令都需要你允许。'**
  String get aiToolAskAll;

  /// No description provided for @aiAllow.
  ///
  /// In zh, this message translates to:
  /// **'允许执行'**
  String get aiAllow;

  /// No description provided for @aiDeny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get aiDeny;

  /// No description provided for @aiShowOutput.
  ///
  /// In zh, this message translates to:
  /// **'显示输出'**
  String get aiShowOutput;

  /// No description provided for @aiHideOutput.
  ///
  /// In zh, this message translates to:
  /// **'收起输出'**
  String get aiHideOutput;

  /// No description provided for @aiNoOutput.
  ///
  /// In zh, this message translates to:
  /// **'（没有输出）'**
  String get aiNoOutput;

  /// No description provided for @aiStepLimit.
  ///
  /// In zh, this message translates to:
  /// **'已达到单条消息的步骤上限；回复「继续」可以接着做。'**
  String get aiStepLimit;

  /// No description provided for @aiToolMode.
  ///
  /// In zh, this message translates to:
  /// **'命令执行'**
  String get aiToolMode;

  /// No description provided for @aiToolModeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'允许 AI 在当前连接的主机上执行命令来排查和处理问题'**
  String get aiToolModeSubtitle;

  /// No description provided for @aiToolModeOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get aiToolModeOff;

  /// No description provided for @aiToolModeAsk.
  ///
  /// In zh, this message translates to:
  /// **'每条命令都询问'**
  String get aiToolModeAsk;

  /// No description provided for @aiToolModeAuto.
  ///
  /// In zh, this message translates to:
  /// **'只读命令自动执行'**
  String get aiToolModeAuto;

  /// No description provided for @aiToolExit.
  ///
  /// In zh, this message translates to:
  /// **'退出码 {code}'**
  String aiToolExit(int code);

  /// No description provided for @aiToolModeAll.
  ///
  /// In zh, this message translates to:
  /// **'全量允许（不再询问）'**
  String get aiToolModeAll;

  /// No description provided for @aiAllowAllTitle.
  ///
  /// In zh, this message translates to:
  /// **'允许 AI 执行所有命令？'**
  String get aiAllowAllTitle;

  /// No description provided for @aiAllowAllBody.
  ///
  /// In zh, this message translates to:
  /// **'开启后，AI 执行任何命令都不再询问你，包括删除文件、修改配置、重启服务等。它能做当前 SSH 用户能做的一切，误操作可能造成数据丢失或服务中断。建议只在测试机上使用。'**
  String get aiAllowAllBody;

  /// No description provided for @aiAllowAllConfirm.
  ///
  /// In zh, this message translates to:
  /// **'仍要开启'**
  String get aiAllowAllConfirm;

  /// No description provided for @splitRight.
  ///
  /// In zh, this message translates to:
  /// **'向右拆分'**
  String get splitRight;

  /// No description provided for @splitDown.
  ///
  /// In zh, this message translates to:
  /// **'向下拆分'**
  String get splitDown;

  /// No description provided for @zoomPane.
  ///
  /// In zh, this message translates to:
  /// **'最大化窗格'**
  String get zoomPane;

  /// No description provided for @restorePane.
  ///
  /// In zh, this message translates to:
  /// **'还原窗格'**
  String get restorePane;

  /// No description provided for @moveToNewTab.
  ///
  /// In zh, this message translates to:
  /// **'拆分到新标签'**
  String get moveToNewTab;

  /// No description provided for @closePane.
  ///
  /// In zh, this message translates to:
  /// **'关闭窗格'**
  String get closePane;

  /// No description provided for @broadcastOn.
  ///
  /// In zh, this message translates to:
  /// **'广播输入到所有窗格'**
  String get broadcastOn;

  /// No description provided for @broadcastOff.
  ///
  /// In zh, this message translates to:
  /// **'停止广播输入'**
  String get broadcastOff;

  /// No description provided for @broadcasting.
  ///
  /// In zh, this message translates to:
  /// **'广播中'**
  String get broadcasting;

  /// No description provided for @workspaceFull.
  ///
  /// In zh, this message translates to:
  /// **'一个工作区最多放 9 个窗格'**
  String get workspaceFull;

  /// No description provided for @closeWorkspaceTitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭这个工作区？'**
  String get closeWorkspaceTitle;

  /// No description provided for @dropHere.
  ///
  /// In zh, this message translates to:
  /// **'放到这里'**
  String get dropHere;

  /// No description provided for @closeWorkspaceBody.
  ///
  /// In zh, this message translates to:
  /// **'会关闭其中的 {count} 个连接。'**
  String closeWorkspaceBody(int count);

  /// No description provided for @workspaceName.
  ///
  /// In zh, this message translates to:
  /// **'工作区 {n}'**
  String workspaceName(int n);

  /// No description provided for @renameWorkspaceHint.
  ///
  /// In zh, this message translates to:
  /// **'点击重命名'**
  String get renameWorkspaceHint;

  /// No description provided for @aiHistory.
  ///
  /// In zh, this message translates to:
  /// **'历史对话'**
  String get aiHistory;

  /// No description provided for @aiHistoryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有历史对话'**
  String get aiHistoryEmpty;

  /// No description provided for @aiHistoryThisHost.
  ///
  /// In zh, this message translates to:
  /// **'这台主机'**
  String get aiHistoryThisHost;

  /// No description provided for @aiHistoryOtherHosts.
  ///
  /// In zh, this message translates to:
  /// **'其他主机'**
  String get aiHistoryOtherHosts;

  /// No description provided for @aiHistoryDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除这条对话'**
  String get aiHistoryDelete;

  /// No description provided for @aiBackToChat.
  ///
  /// In zh, this message translates to:
  /// **'返回对话'**
  String get aiBackToChat;

  /// No description provided for @aiClearHistory.
  ///
  /// In zh, this message translates to:
  /// **'清除 AI 对话记录'**
  String get aiClearHistory;

  /// No description provided for @aiClearHistorySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'对话记录加密保存在本机，最多保留 200 条'**
  String get aiClearHistorySubtitle;

  /// No description provided for @aiClearHistoryTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除所有 AI 对话记录？'**
  String get aiClearHistoryTitle;

  /// No description provided for @aiClearHistoryBody.
  ///
  /// In zh, this message translates to:
  /// **'所有主机的 AI 对话都会被删除，无法恢复。'**
  String get aiClearHistoryBody;

  /// No description provided for @aiClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get aiClear;

  /// No description provided for @filesShow.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get filesShow;

  /// No description provided for @filesHide.
  ///
  /// In zh, this message translates to:
  /// **'关闭文件'**
  String get filesHide;

  /// No description provided for @filesBack.
  ///
  /// In zh, this message translates to:
  /// **'后退'**
  String get filesBack;

  /// No description provided for @filesForward.
  ///
  /// In zh, this message translates to:
  /// **'前进'**
  String get filesForward;

  /// No description provided for @filesUp.
  ///
  /// In zh, this message translates to:
  /// **'上一级'**
  String get filesUp;

  /// No description provided for @filesRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get filesRefresh;

  /// No description provided for @filesFollow.
  ///
  /// In zh, this message translates to:
  /// **'跟随终端当前目录'**
  String get filesFollow;

  /// No description provided for @filesShowHidden.
  ///
  /// In zh, this message translates to:
  /// **'显示隐藏文件'**
  String get filesShowHidden;

  /// No description provided for @filesHideHidden.
  ///
  /// In zh, this message translates to:
  /// **'不显示隐藏文件'**
  String get filesHideHidden;

  /// No description provided for @viewIcons.
  ///
  /// In zh, this message translates to:
  /// **'图标'**
  String get viewIcons;

  /// No description provided for @viewList.
  ///
  /// In zh, this message translates to:
  /// **'列表'**
  String get viewList;

  /// No description provided for @viewColumns.
  ///
  /// In zh, this message translates to:
  /// **'分栏'**
  String get viewColumns;

  /// No description provided for @viewGallery.
  ///
  /// In zh, this message translates to:
  /// **'画廊'**
  String get viewGallery;

  /// No description provided for @colName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get colName;

  /// No description provided for @colModified.
  ///
  /// In zh, this message translates to:
  /// **'修改日期'**
  String get colModified;

  /// No description provided for @colSize.
  ///
  /// In zh, this message translates to:
  /// **'大小'**
  String get colSize;

  /// No description provided for @colKind.
  ///
  /// In zh, this message translates to:
  /// **'种类'**
  String get colKind;

  /// No description provided for @filesEmpty.
  ///
  /// In zh, this message translates to:
  /// **'空文件夹'**
  String get filesEmpty;

  /// No description provided for @filesNotConnected.
  ///
  /// In zh, this message translates to:
  /// **'连接后才能浏览文件'**
  String get filesNotConnected;

  /// No description provided for @filesLocating.
  ///
  /// In zh, this message translates to:
  /// **'正在定位终端目录…'**
  String get filesLocating;

  /// No description provided for @filesOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开'**
  String get filesOpen;

  /// No description provided for @filesCdHere.
  ///
  /// In zh, this message translates to:
  /// **'在终端中进入'**
  String get filesCdHere;

  /// No description provided for @filesOpenNewTabHere.
  ///
  /// In zh, this message translates to:
  /// **'在此位置新建窗口'**
  String get filesOpenNewTabHere;

  /// No description provided for @filesCopyPath.
  ///
  /// In zh, this message translates to:
  /// **'复制路径'**
  String get filesCopyPath;

  /// No description provided for @filesDownload.
  ///
  /// In zh, this message translates to:
  /// **'下载…'**
  String get filesDownload;

  /// No description provided for @filesNoPreview.
  ///
  /// In zh, this message translates to:
  /// **'没有预览'**
  String get filesNoPreview;

  /// No description provided for @filesPermissions.
  ///
  /// In zh, this message translates to:
  /// **'权限'**
  String get filesPermissions;

  /// No description provided for @kindFolder.
  ///
  /// In zh, this message translates to:
  /// **'文件夹'**
  String get kindFolder;

  /// No description provided for @kindImage.
  ///
  /// In zh, this message translates to:
  /// **'图片'**
  String get kindImage;

  /// No description provided for @kindText.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get kindText;

  /// No description provided for @kindCode.
  ///
  /// In zh, this message translates to:
  /// **'代码'**
  String get kindCode;

  /// No description provided for @kindArchive.
  ///
  /// In zh, this message translates to:
  /// **'压缩包'**
  String get kindArchive;

  /// No description provided for @kindVideo.
  ///
  /// In zh, this message translates to:
  /// **'视频'**
  String get kindVideo;

  /// No description provided for @kindAudio.
  ///
  /// In zh, this message translates to:
  /// **'音频'**
  String get kindAudio;

  /// No description provided for @kindPdf.
  ///
  /// In zh, this message translates to:
  /// **'PDF 文稿'**
  String get kindPdf;

  /// No description provided for @kindDocument.
  ///
  /// In zh, this message translates to:
  /// **'文档'**
  String get kindDocument;

  /// No description provided for @kindExecutable.
  ///
  /// In zh, this message translates to:
  /// **'可执行文件'**
  String get kindExecutable;

  /// No description provided for @kindFile.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get kindFile;

  /// No description provided for @kindLink.
  ///
  /// In zh, this message translates to:
  /// **'替身'**
  String get kindLink;

  /// No description provided for @filesItems.
  ///
  /// In zh, this message translates to:
  /// **'{n} 项'**
  String filesItems(int n);

  /// No description provided for @filesError.
  ///
  /// In zh, this message translates to:
  /// **'无法打开：{error}'**
  String filesError(String error);

  /// No description provided for @filesDownloaded.
  ///
  /// In zh, this message translates to:
  /// **'已下载到 {path}'**
  String filesDownloaded(String path);

  /// No description provided for @filesDownloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载 {name}…'**
  String filesDownloading(String name);

  /// No description provided for @aiAddProvider.
  ///
  /// In zh, this message translates to:
  /// **'添加 AI 供应商'**
  String get aiAddProvider;

  /// No description provided for @aiNoProviders.
  ///
  /// In zh, this message translates to:
  /// **'还没有添加 AI 供应商'**
  String get aiNoProviders;

  /// No description provided for @aiNoProvidersHint.
  ///
  /// In zh, this message translates to:
  /// **'添加一个供应商并填入 API Key，就可以在终端页使用 AI 助手'**
  String get aiNoProvidersHint;

  /// No description provided for @aiAlreadyAdded.
  ///
  /// In zh, this message translates to:
  /// **'已添加'**
  String get aiAlreadyAdded;

  /// No description provided for @filesUpload.
  ///
  /// In zh, this message translates to:
  /// **'上传文件…'**
  String get filesUpload;

  /// No description provided for @filesUploadHere.
  ///
  /// In zh, this message translates to:
  /// **'上传文件到这里…'**
  String get filesUploadHere;

  /// No description provided for @dropResolving.
  ///
  /// In zh, this message translates to:
  /// **'正在获取当前目录…'**
  String get dropResolving;

  /// No description provided for @uploadNotConnected.
  ///
  /// In zh, this message translates to:
  /// **'未连接，无法上传'**
  String get uploadNotConnected;

  /// No description provided for @overwriteTitle.
  ///
  /// In zh, this message translates to:
  /// **'替换已有的项目？'**
  String get overwriteTitle;

  /// No description provided for @overwriteReplace.
  ///
  /// In zh, this message translates to:
  /// **'替换'**
  String get overwriteReplace;

  /// No description provided for @overwriteSkip.
  ///
  /// In zh, this message translates to:
  /// **'跳过'**
  String get overwriteSkip;

  /// No description provided for @dropToUpload.
  ///
  /// In zh, this message translates to:
  /// **'松开上传到 {path}'**
  String dropToUpload(String path);

  /// No description provided for @uploadProgress.
  ///
  /// In zh, this message translates to:
  /// **'正在上传到 {path}'**
  String uploadProgress(String path);

  /// No description provided for @uploadDone.
  ///
  /// In zh, this message translates to:
  /// **'已上传 {count} 个文件到 {path}'**
  String uploadDone(int count, String path);

  /// No description provided for @uploadFailed.
  ///
  /// In zh, this message translates to:
  /// **'上传失败：{error}'**
  String uploadFailed(String error);

  /// No description provided for @overwriteBody.
  ///
  /// In zh, this message translates to:
  /// **'{path} 里已有同名项目：{names}'**
  String overwriteBody(String path, String names);

  /// No description provided for @uploadCount.
  ///
  /// In zh, this message translates to:
  /// **'{done}/{total} 个文件'**
  String uploadCount(int done, int total);

  /// No description provided for @aiToolHiddenChars.
  ///
  /// In zh, this message translates to:
  /// **'命令里有不可见或反向的字符（已标成 <U+…>），可能和看上去的不一样，请仔细确认。'**
  String get aiToolHiddenChars;

  /// No description provided for @aiToolOnHost.
  ///
  /// In zh, this message translates to:
  /// **'在 {host} 上执行'**
  String aiToolOnHost(String host);

  /// No description provided for @aiPasteRunsTitle.
  ///
  /// In zh, this message translates to:
  /// **'粘贴后会直接执行'**
  String get aiPasteRunsTitle;

  /// No description provided for @aiPasteAnyway.
  ///
  /// In zh, this message translates to:
  /// **'仍要粘贴'**
  String get aiPasteAnyway;

  /// No description provided for @aiPasteRunsBody.
  ///
  /// In zh, this message translates to:
  /// **'这台服务器的 Shell 没有开启安全粘贴，多行内容粘贴后，前 {n} 行会像按了回车一样立即执行。'**
  String aiPasteRunsBody(int n);

  /// No description provided for @aiBaseUrlHttps.
  ///
  /// In zh, this message translates to:
  /// **'需要使用 https://，否则 API Key 会明文传输（本机 http://localhost 除外）'**
  String get aiBaseUrlHttps;

  /// No description provided for @aiAllowAllActive.
  ///
  /// In zh, this message translates to:
  /// **'全量允许已开启：AI 执行任何命令都不会询问你。点此去设置更改'**
  String get aiAllowAllActive;

  /// No description provided for @workbench.
  ///
  /// In zh, this message translates to:
  /// **'工作台'**
  String get workbench;

  /// No description provided for @reconnectingIn.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒后自动重连（第 {attempt}/{total} 次）'**
  String reconnectingIn(int seconds, int attempt, int total);

  /// No description provided for @reconnectGaveUp.
  ///
  /// In zh, this message translates to:
  /// **'已重连 {count} 次仍未成功，停止自动重连'**
  String reconnectGaveUp(int count);

  /// No description provided for @reconnectBanner.
  ///
  /// In zh, this message translates to:
  /// **'连接已断开，{seconds} 秒后重连（{attempt}/{total}）'**
  String reconnectBanner(int seconds, int attempt, int total);

  /// No description provided for @reconnectingNow.
  ///
  /// In zh, this message translates to:
  /// **'正在重连（{attempt}/{total}）…'**
  String reconnectingNow(int attempt, int total);

  /// No description provided for @reconnectNow.
  ///
  /// In zh, this message translates to:
  /// **'立即重连'**
  String get reconnectNow;

  /// No description provided for @settingsReconnect.
  ///
  /// In zh, this message translates to:
  /// **'自动重连'**
  String get settingsReconnect;

  /// No description provided for @settingsReconnectSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'SSH 连接意外断开后自动重新连接；输入 exit 退出不会重连'**
  String get settingsReconnectSubtitle;

  /// No description provided for @settingsReconnectAttempts.
  ///
  /// In zh, this message translates to:
  /// **'重连次数'**
  String get settingsReconnectAttempts;

  /// No description provided for @settingsReconnectDelay.
  ///
  /// In zh, this message translates to:
  /// **'重连间隔'**
  String get settingsReconnectDelay;

  /// No description provided for @reconnectAttemptsValue.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次'**
  String reconnectAttemptsValue(int count);

  /// No description provided for @reconnectDelayValue.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒'**
  String reconnectDelayValue(int seconds);

  /// No description provided for @sshSection.
  ///
  /// In zh, this message translates to:
  /// **'SSH 连接'**
  String get sshSection;

  /// No description provided for @settingsHighlight.
  ///
  /// In zh, this message translates to:
  /// **'命令语法高亮'**
  String get settingsHighlight;

  /// No description provided for @settingsHighlightSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在终端里为正在输入的命令着色，只在本机显示，不修改服务器'**
  String get settingsHighlightSubtitle;

  /// No description provided for @highlightCommand.
  ///
  /// In zh, this message translates to:
  /// **'命令'**
  String get highlightCommand;

  /// No description provided for @highlightDangerous.
  ///
  /// In zh, this message translates to:
  /// **'危险命令'**
  String get highlightDangerous;

  /// No description provided for @highlightOption.
  ///
  /// In zh, this message translates to:
  /// **'选项'**
  String get highlightOption;

  /// No description provided for @highlightString.
  ///
  /// In zh, this message translates to:
  /// **'字符串'**
  String get highlightString;

  /// No description provided for @highlightVariable.
  ///
  /// In zh, this message translates to:
  /// **'变量'**
  String get highlightVariable;

  /// No description provided for @highlightOperator.
  ///
  /// In zh, this message translates to:
  /// **'管道/重定向'**
  String get highlightOperator;

  /// No description provided for @highlightComment.
  ///
  /// In zh, this message translates to:
  /// **'注释'**
  String get highlightComment;

  /// No description provided for @highlightResetAll.
  ///
  /// In zh, this message translates to:
  /// **'全部恢复默认'**
  String get highlightResetAll;

  /// No description provided for @highlightDefault.
  ///
  /// In zh, this message translates to:
  /// **'默认颜色'**
  String get highlightDefault;

  /// No description provided for @aiOpenLinkTitle.
  ///
  /// In zh, this message translates to:
  /// **'打开这个链接？'**
  String get aiOpenLinkTitle;

  /// No description provided for @aiOpenLink.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器中打开'**
  String get aiOpenLink;

  /// No description provided for @localTerminal.
  ///
  /// In zh, this message translates to:
  /// **'本地终端'**
  String get localTerminal;

  /// No description provided for @localTerminalFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法启动本地终端：{reason}'**
  String localTerminalFailed(String reason);

  /// No description provided for @localTerminalEnded.
  ///
  /// In zh, this message translates to:
  /// **'[本地终端已退出]'**
  String get localTerminalEnded;

  /// No description provided for @diskSystem.
  ///
  /// In zh, this message translates to:
  /// **'系统盘'**
  String get diskSystem;

  /// No description provided for @autoCheckUpdates.
  ///
  /// In zh, this message translates to:
  /// **'自动检查更新'**
  String get autoCheckUpdates;

  /// No description provided for @autoCheckUpdatesSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'启动时检查 GitHub 上是否有新版本，有就提示；关闭后只能在设置页底部手动检查'**
  String get autoCheckUpdatesSubtitle;

  /// No description provided for @updateCheck.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get updateCheck;

  /// No description provided for @updateChecking.
  ///
  /// In zh, this message translates to:
  /// **'正在检查…'**
  String get updateChecking;

  /// No description provided for @updateCheckFailed.
  ///
  /// In zh, this message translates to:
  /// **'检查更新失败，请稍后再试'**
  String get updateCheckFailed;

  /// No description provided for @updateUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'已是最新版本（{version}）'**
  String updateUpToDate(String version);

  /// No description provided for @updateAvailableTitle.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本 v{version}'**
  String updateAvailableTitle(String version);

  /// No description provided for @updateAvailableBody.
  ///
  /// In zh, this message translates to:
  /// **'当前版本 v{current}。点击「前往下载页」到 GitHub 下载最新版。'**
  String updateAvailableBody(String current);

  /// No description provided for @updateAvailableInPlaceBody.
  ///
  /// In zh, this message translates to:
  /// **'当前版本 v{current}。点击「立即更新」将自动下载并替换当前应用，完成后自动重启。'**
  String updateAvailableInPlaceBody(String current);

  /// No description provided for @updateAvailableReadOnlyBody.
  ///
  /// In zh, this message translates to:
  /// **'当前版本 v{current}。当前正在只读磁盘映像或临时位置运行，请先将 uessh 移至「应用程序」后再使用应用内升级，或前往 GitHub 手动下载。'**
  String updateAvailableReadOnlyBody(String current);

  /// No description provided for @updateLater.
  ///
  /// In zh, this message translates to:
  /// **'下次再说～'**
  String get updateLater;

  /// No description provided for @updateGo.
  ///
  /// In zh, this message translates to:
  /// **'前往下载页'**
  String get updateGo;

  /// No description provided for @updateNow.
  ///
  /// In zh, this message translates to:
  /// **'立即更新'**
  String get updateNow;

  /// No description provided for @updateRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get updateRetry;

  /// No description provided for @updateIgnore.
  ///
  /// In zh, this message translates to:
  /// **'忽略此版本'**
  String get updateIgnore;

  /// No description provided for @updatePhaseResolving.
  ///
  /// In zh, this message translates to:
  /// **'正在获取更新包信息…'**
  String get updatePhaseResolving;

  /// No description provided for @updatePhaseDownloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载更新… {progress}'**
  String updatePhaseDownloading(String progress);

  /// No description provided for @updatePhaseVerifying.
  ///
  /// In zh, this message translates to:
  /// **'正在校验安装包完整性…'**
  String get updatePhaseVerifying;

  /// No description provided for @updatePhaseExtracting.
  ///
  /// In zh, this message translates to:
  /// **'正在解压并准备替换…'**
  String get updatePhaseExtracting;

  /// No description provided for @updatePhaseInstalling.
  ///
  /// In zh, this message translates to:
  /// **'正在替换应用并重启…'**
  String get updatePhaseInstalling;

  /// No description provided for @updateFailed.
  ///
  /// In zh, this message translates to:
  /// **'更新失败：{reason}'**
  String updateFailed(String reason);

  /// No description provided for @mcpSection.
  ///
  /// In zh, this message translates to:
  /// **'MCP 服务器'**
  String get mcpSection;

  /// No description provided for @mcpEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用本地 MCP 服务器'**
  String get mcpEnable;

  /// No description provided for @mcpEnableSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'允许本机外部 AI 客户端通过 MCP 向已连接服务器发送指令并读取终端输出（仅监听 127.0.0.1）'**
  String get mcpEnableSubtitle;

  /// No description provided for @mcpRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中：{url}'**
  String mcpRunning(String url);

  /// No description provided for @mcpStopped.
  ///
  /// In zh, this message translates to:
  /// **'未启动'**
  String get mcpStopped;

  /// No description provided for @mcpError.
  ///
  /// In zh, this message translates to:
  /// **'启动失败：{error}'**
  String mcpError(String error);

  /// No description provided for @mcpPort.
  ///
  /// In zh, this message translates to:
  /// **'监听端口'**
  String get mcpPort;

  /// No description provided for @mcpPortSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'本机回环地址 127.0.0.1 的端口号（1024–65535）'**
  String get mcpPortSubtitle;

  /// No description provided for @mcpPortInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入 1024 到 65535 之间的端口号'**
  String get mcpPortInvalid;

  /// No description provided for @mcpApprovalMode.
  ///
  /// In zh, this message translates to:
  /// **'指令安全策略'**
  String get mcpApprovalMode;

  /// No description provided for @mcpApprovalModeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'控制外部 AI 通过 MCP 执行指令前的确认方式'**
  String get mcpApprovalModeSubtitle;

  /// No description provided for @mcpApprovalReadOnly.
  ///
  /// In zh, this message translates to:
  /// **'智能分级（只读自动，修改确认）'**
  String get mcpApprovalReadOnly;

  /// No description provided for @mcpApprovalAskAll.
  ///
  /// In zh, this message translates to:
  /// **'每次都弹窗确认'**
  String get mcpApprovalAskAll;

  /// No description provided for @mcpApprovalAllowAll.
  ///
  /// In zh, this message translates to:
  /// **'全部自动执行（高风险）'**
  String get mcpApprovalAllowAll;

  /// No description provided for @mcpAllowAllTitle.
  ///
  /// In zh, this message translates to:
  /// **'允许外部 MCP 客户端不经确认执行任意命令？'**
  String get mcpAllowAllTitle;

  /// No description provided for @mcpAllowAllBody.
  ///
  /// In zh, this message translates to:
  /// **'开启后，任何持有访问令牌的本机 AI 客户端都可以直接在你的服务器上运行任意命令（包括删除文件、修改配置等），不再弹窗询问。'**
  String get mcpAllowAllBody;

  /// No description provided for @mcpEndpoint.
  ///
  /// In zh, this message translates to:
  /// **'服务地址'**
  String get mcpEndpoint;

  /// No description provided for @mcpToken.
  ///
  /// In zh, this message translates to:
  /// **'访问令牌（Bearer Token）'**
  String get mcpToken;

  /// No description provided for @mcpTokenLocked.
  ///
  /// In zh, this message translates to:
  /// **'解锁保险库后可用'**
  String get mcpTokenLocked;

  /// No description provided for @mcpTokenCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制访问令牌'**
  String get mcpTokenCopied;

  /// No description provided for @mcpRegenerateToken.
  ///
  /// In zh, this message translates to:
  /// **'重新生成令牌'**
  String get mcpRegenerateToken;

  /// No description provided for @mcpTokenRegenerated.
  ///
  /// In zh, this message translates to:
  /// **'已重新生成访问令牌，旧客户端需更新配置'**
  String get mcpTokenRegenerated;

  /// No description provided for @mcpCopyConfig.
  ///
  /// In zh, this message translates to:
  /// **'复制 MCP 配置'**
  String get mcpCopyConfig;

  /// No description provided for @mcpConfigCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制 MCP 客户端 JSON 配置'**
  String get mcpConfigCopied;

  /// No description provided for @mcpEndpointCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制服务地址'**
  String get mcpEndpointCopied;

  /// No description provided for @mcpApproveTitle.
  ///
  /// In zh, this message translates to:
  /// **'MCP 请求执行命令'**
  String get mcpApproveTitle;

  /// No description provided for @mcpApproveReadTitle.
  ///
  /// In zh, this message translates to:
  /// **'MCP 请求读取终端内容'**
  String get mcpApproveReadTitle;

  /// No description provided for @mcpApproveReadBody.
  ///
  /// In zh, this message translates to:
  /// **'外部 AI 客户端想要读取此终端最近 {lines} 行屏幕输出。'**
  String mcpApproveReadBody(int lines);

  /// No description provided for @mcpApproveOpenTitle.
  ///
  /// In zh, this message translates to:
  /// **'MCP 请求连接主机'**
  String get mcpApproveOpenTitle;

  /// No description provided for @mcpApproveOpenBody.
  ///
  /// In zh, this message translates to:
  /// **'外部 AI 客户端想要打开 {host} 的终端连接。'**
  String mcpApproveOpenBody(String host);

  /// No description provided for @mcpApprovePurpose.
  ///
  /// In zh, this message translates to:
  /// **'说明：{purpose}'**
  String mcpApprovePurpose(String purpose);

  /// No description provided for @mcpApproveAllow.
  ///
  /// In zh, this message translates to:
  /// **'允许'**
  String get mcpApproveAllow;

  /// No description provided for @mcpApproveDeny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get mcpApproveDeny;

  /// No description provided for @mcpApproveAddHostTitle.
  ///
  /// In zh, this message translates to:
  /// **'MCP 请求新增主机'**
  String get mcpApproveAddHostTitle;

  /// No description provided for @mcpApproveUpdateHostTitle.
  ///
  /// In zh, this message translates to:
  /// **'MCP 请求修改主机'**
  String get mcpApproveUpdateHostTitle;

  /// No description provided for @mcpApproveHostChanges.
  ///
  /// In zh, this message translates to:
  /// **'变更字段'**
  String get mcpApproveHostChanges;

  /// No description provided for @mcpApproveCredentialsIncluded.
  ///
  /// In zh, this message translates to:
  /// **'包含凭据更新（将加密存入保险库）'**
  String get mcpApproveCredentialsIncluded;

  /// No description provided for @mcpApproveCredentialsCleared.
  ///
  /// In zh, this message translates to:
  /// **'将清除已保存的凭据'**
  String get mcpApproveCredentialsCleared;

  /// No description provided for @newSnippet.
  ///
  /// In zh, this message translates to:
  /// **'新建代码片段'**
  String get newSnippet;

  /// No description provided for @editSnippet.
  ///
  /// In zh, this message translates to:
  /// **'编辑代码片段'**
  String get editSnippet;

  /// No description provided for @searchSnippets.
  ///
  /// In zh, this message translates to:
  /// **'搜索代码片段…'**
  String get searchSnippets;

  /// No description provided for @loadSnippetsFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法读取代码片段'**
  String get loadSnippetsFailed;

  /// No description provided for @snippetName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get snippetName;

  /// No description provided for @snippetNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：查看磁盘占用、清理日志脚本'**
  String get snippetNameHint;

  /// No description provided for @snippetNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写代码片段名称'**
  String get snippetNameRequired;

  /// No description provided for @snippetLanguage.
  ///
  /// In zh, this message translates to:
  /// **'脚本类型'**
  String get snippetLanguage;

  /// No description provided for @snippetLangAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get snippetLangAll;

  /// No description provided for @snippetLangShell.
  ///
  /// In zh, this message translates to:
  /// **'Shell (sh)'**
  String get snippetLangShell;

  /// No description provided for @snippetLangBash.
  ///
  /// In zh, this message translates to:
  /// **'Bash'**
  String get snippetLangBash;

  /// No description provided for @snippetLangPython.
  ///
  /// In zh, this message translates to:
  /// **'Python'**
  String get snippetLangPython;

  /// No description provided for @snippetLangPowerShell.
  ///
  /// In zh, this message translates to:
  /// **'PowerShell'**
  String get snippetLangPowerShell;

  /// No description provided for @snippetLangNode.
  ///
  /// In zh, this message translates to:
  /// **'Node.js'**
  String get snippetLangNode;

  /// No description provided for @snippetLangOther.
  ///
  /// In zh, this message translates to:
  /// **'纯文本'**
  String get snippetLangOther;

  /// No description provided for @snippetGroup.
  ///
  /// In zh, this message translates to:
  /// **'分组（可选）'**
  String get snippetGroup;

  /// No description provided for @snippetGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：运维、Docker、监控'**
  String get snippetGroupHint;

  /// No description provided for @snippetDescription.
  ///
  /// In zh, this message translates to:
  /// **'说明（可选）'**
  String get snippetDescription;

  /// No description provided for @snippetDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'简短说明这个脚本的用途'**
  String get snippetDescriptionHint;

  /// No description provided for @snippetContent.
  ///
  /// In zh, this message translates to:
  /// **'脚本内容'**
  String get snippetContent;

  /// No description provided for @snippetContentHint.
  ///
  /// In zh, this message translates to:
  /// **'输入命令或脚本，支持使用 {example} 作为参数占位符'**
  String snippetContentHint(String example);

  /// No description provided for @snippetContentRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写脚本内容'**
  String get snippetContentRequired;

  /// No description provided for @snippetImportFile.
  ///
  /// In zh, this message translates to:
  /// **'从文件导入'**
  String get snippetImportFile;

  /// No description provided for @snippetPlaceholdersHint.
  ///
  /// In zh, this message translates to:
  /// **'检测到参数占位符（运行时自动弹窗填写）：'**
  String get snippetPlaceholdersHint;

  /// No description provided for @snippetRun.
  ///
  /// In zh, this message translates to:
  /// **'运行'**
  String get snippetRun;

  /// No description provided for @snippetInsert.
  ///
  /// In zh, this message translates to:
  /// **'填入终端'**
  String get snippetInsert;

  /// No description provided for @snippetSendToTerminal.
  ///
  /// In zh, this message translates to:
  /// **'发送到终端'**
  String get snippetSendToTerminal;

  /// No description provided for @snippetCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制代码片段'**
  String get snippetCopied;

  /// No description provided for @snippetSent.
  ///
  /// In zh, this message translates to:
  /// **'已发送到 {target}'**
  String snippetSent(String target);

  /// No description provided for @snippetNoActiveTerminal.
  ///
  /// In zh, this message translates to:
  /// **'当前没有已连接的终端会话'**
  String get snippetNoActiveTerminal;

  /// No description provided for @snippetConnectFirst.
  ///
  /// In zh, this message translates to:
  /// **'连接终端后可一键运行或填入代码片段'**
  String get snippetConnectFirst;

  /// No description provided for @snippetFillVarsTitle.
  ///
  /// In zh, this message translates to:
  /// **'填写参数 · {name}'**
  String snippetFillVarsTitle(String name);

  /// No description provided for @deleteSnippetTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除代码片段“{name}”？'**
  String deleteSnippetTitle(String name);

  /// No description provided for @deleteSnippetBody.
  ///
  /// In zh, this message translates to:
  /// **'删除后无法恢复。'**
  String get deleteSnippetBody;

  /// No description provided for @showSnippetsPanel.
  ///
  /// In zh, this message translates to:
  /// **'显示代码片段'**
  String get showSnippetsPanel;

  /// No description provided for @hideSnippetsPanel.
  ///
  /// In zh, this message translates to:
  /// **'隐藏代码片段'**
  String get hideSnippetsPanel;

  /// No description provided for @closeSnippetsPanel.
  ///
  /// In zh, this message translates to:
  /// **'关闭代码片段'**
  String get closeSnippetsPanel;

  /// No description provided for @snippetInfoTitle.
  ///
  /// In zh, this message translates to:
  /// **'代码片段信息'**
  String get snippetInfoTitle;

  /// No description provided for @snippetUntitled.
  ///
  /// In zh, this message translates to:
  /// **'未命名脚本'**
  String get snippetUntitled;

  /// No description provided for @snippetExecutionTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行方式'**
  String get snippetExecutionTitle;

  /// No description provided for @snippetExecShellHint.
  ///
  /// In zh, this message translates to:
  /// **'单行命令直接在当前 Shell 运行；多行脚本通过 sh -s heredoc 运行。'**
  String get snippetExecShellHint;

  /// No description provided for @snippetExecBashHint.
  ///
  /// In zh, this message translates to:
  /// **'通过 bash -s heredoc 运行，不在服务器留下临时文件。'**
  String get snippetExecBashHint;

  /// No description provided for @snippetExecPythonHint.
  ///
  /// In zh, this message translates to:
  /// **'通过 python3 - heredoc 运行，支持完整多行 Python 脚本。'**
  String get snippetExecPythonHint;

  /// No description provided for @snippetExecPowerShellHint.
  ///
  /// In zh, this message translates to:
  /// **'Windows 本地终端直接执行；Linux/macOS 通过 pwsh 运行。'**
  String get snippetExecPowerShellHint;

  /// No description provided for @snippetExecNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'通过 node - heredoc 运行 JavaScript 脚本。'**
  String get snippetExecNodeHint;

  /// No description provided for @snippetExecOtherHint.
  ///
  /// In zh, this message translates to:
  /// **'按纯文本直接发送到当前终端。'**
  String get snippetExecOtherHint;

  /// No description provided for @newForward.
  ///
  /// In zh, this message translates to:
  /// **'新建转发'**
  String get newForward;

  /// No description provided for @editForward.
  ///
  /// In zh, this message translates to:
  /// **'编辑转发'**
  String get editForward;

  /// No description provided for @searchForwards.
  ///
  /// In zh, this message translates to:
  /// **'搜索转发规则…'**
  String get searchForwards;

  /// No description provided for @loadForwardsFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法读取转发规则'**
  String get loadForwardsFailed;

  /// No description provided for @forwardStopAll.
  ///
  /// In zh, this message translates to:
  /// **'全部停止'**
  String get forwardStopAll;

  /// No description provided for @forwardFilterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get forwardFilterAll;

  /// No description provided for @forwardFilterActive.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get forwardFilterActive;

  /// No description provided for @forwardTypeLocal.
  ///
  /// In zh, this message translates to:
  /// **'本地 (-L)'**
  String get forwardTypeLocal;

  /// No description provided for @forwardTypeRemote.
  ///
  /// In zh, this message translates to:
  /// **'远程 (-R)'**
  String get forwardTypeRemote;

  /// No description provided for @forwardTypeDynamic.
  ///
  /// In zh, this message translates to:
  /// **'动态 (-D)'**
  String get forwardTypeDynamic;

  /// No description provided for @forwardBadgeLocal.
  ///
  /// In zh, this message translates to:
  /// **'本地'**
  String get forwardBadgeLocal;

  /// No description provided for @forwardBadgeRemote.
  ///
  /// In zh, this message translates to:
  /// **'远程'**
  String get forwardBadgeRemote;

  /// No description provided for @forwardBadgeDynamic.
  ///
  /// In zh, this message translates to:
  /// **'SOCKS5'**
  String get forwardBadgeDynamic;

  /// No description provided for @forwardLocalDesc.
  ///
  /// In zh, this message translates to:
  /// **'将本地端口转发到远程服务器可访问的目标地址（常用于访问内网数据库、Web 服务）'**
  String get forwardLocalDesc;

  /// No description provided for @forwardRemoteDesc.
  ///
  /// In zh, this message translates to:
  /// **'在远程服务器监听端口，将访问转发回本机或本机局域网服务'**
  String get forwardRemoteDesc;

  /// No description provided for @forwardDynamicDesc.
  ///
  /// In zh, this message translates to:
  /// **'在本地开启 SOCKS5 代理，通过 SSH 服务器动态转发任意目标流量'**
  String get forwardDynamicDesc;

  /// No description provided for @forwardRemoteGatewayHint.
  ///
  /// In zh, this message translates to:
  /// **'提示：远程监听 0.0.0.0 需服务器 sshd 开启 GatewayPorts yes'**
  String get forwardRemoteGatewayHint;

  /// No description provided for @forwardName.
  ///
  /// In zh, this message translates to:
  /// **'名称（可选）'**
  String get forwardName;

  /// No description provided for @forwardNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：生产 MySQL、SOCKS5 代理'**
  String get forwardNameHint;

  /// No description provided for @forwardType.
  ///
  /// In zh, this message translates to:
  /// **'转发类型'**
  String get forwardType;

  /// No description provided for @forwardHost.
  ///
  /// In zh, this message translates to:
  /// **'SSH 主机'**
  String get forwardHost;

  /// No description provided for @forwardNoHostsHint.
  ///
  /// In zh, this message translates to:
  /// **'还没有已保存的主机，请先在“主机”页添加一台服务器。'**
  String get forwardNoHostsHint;

  /// No description provided for @forwardLocalListen.
  ///
  /// In zh, this message translates to:
  /// **'本地监听'**
  String get forwardLocalListen;

  /// No description provided for @forwardRemoteListen.
  ///
  /// In zh, this message translates to:
  /// **'远程监听'**
  String get forwardRemoteListen;

  /// No description provided for @forwardSocksListen.
  ///
  /// In zh, this message translates to:
  /// **'本地 SOCKS5 监听'**
  String get forwardSocksListen;

  /// No description provided for @forwardRemoteTarget.
  ///
  /// In zh, this message translates to:
  /// **'远程目标'**
  String get forwardRemoteTarget;

  /// No description provided for @forwardLocalTarget.
  ///
  /// In zh, this message translates to:
  /// **'本地目标'**
  String get forwardLocalTarget;

  /// No description provided for @forwardBindAddress.
  ///
  /// In zh, this message translates to:
  /// **'监听地址'**
  String get forwardBindAddress;

  /// No description provided for @forwardPort.
  ///
  /// In zh, this message translates to:
  /// **'端口'**
  String get forwardPort;

  /// No description provided for @forwardTargetAddress.
  ///
  /// In zh, this message translates to:
  /// **'目标地址'**
  String get forwardTargetAddress;

  /// No description provided for @forwardAddressRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入地址'**
  String get forwardAddressRequired;

  /// No description provided for @forwardPortInvalid.
  ///
  /// In zh, this message translates to:
  /// **'端口需为 1–65535'**
  String get forwardPortInvalid;

  /// No description provided for @forwardAutoStart.
  ///
  /// In zh, this message translates to:
  /// **'连接主机时自动启动'**
  String get forwardAutoStart;

  /// No description provided for @forwardAutoStartSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'终端连上该主机时自动开启此转发'**
  String get forwardAutoStartSubtitle;

  /// No description provided for @forwardNote.
  ///
  /// In zh, this message translates to:
  /// **'备注（可选）'**
  String get forwardNote;

  /// No description provided for @forwardNoteHint.
  ///
  /// In zh, this message translates to:
  /// **'简短记录用途'**
  String get forwardNoteHint;

  /// No description provided for @forwardCliPreview.
  ///
  /// In zh, this message translates to:
  /// **'等效 SSH 命令'**
  String get forwardCliPreview;

  /// No description provided for @forwardStart.
  ///
  /// In zh, this message translates to:
  /// **'启动转发'**
  String get forwardStart;

  /// No description provided for @forwardStop.
  ///
  /// In zh, this message translates to:
  /// **'停止转发'**
  String get forwardStop;

  /// No description provided for @forwardStatusStopped.
  ///
  /// In zh, this message translates to:
  /// **'未运行'**
  String get forwardStatusStopped;

  /// No description provided for @forwardStatusStarting.
  ///
  /// In zh, this message translates to:
  /// **'正在启动…'**
  String get forwardStatusStarting;

  /// No description provided for @forwardStatusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get forwardStatusRunning;

  /// No description provided for @forwardStatusError.
  ///
  /// In zh, this message translates to:
  /// **'出错'**
  String get forwardStatusError;

  /// No description provided for @forwardActiveSummary.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个运行中'**
  String forwardActiveSummary(int count);

  /// No description provided for @forwardConnections.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个连接'**
  String forwardConnections(int count);

  /// No description provided for @forwardAnyTarget.
  ///
  /// In zh, this message translates to:
  /// **'任意目标'**
  String get forwardAnyTarget;

  /// No description provided for @forwardAutoBadge.
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get forwardAutoBadge;

  /// No description provided for @forwardHostMissing.
  ///
  /// In zh, this message translates to:
  /// **'关联主机不存在或已被删除'**
  String get forwardHostMissing;

  /// No description provided for @forwardAddressCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制地址：{address}'**
  String forwardAddressCopied(String address);

  /// No description provided for @forwardCopyAddress.
  ///
  /// In zh, this message translates to:
  /// **'复制监听地址'**
  String get forwardCopyAddress;

  /// No description provided for @deleteForwardTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除转发“{name}”？'**
  String deleteForwardTitle(String name);

  /// No description provided for @deleteForwardBody.
  ///
  /// In zh, this message translates to:
  /// **'如果该转发正在运行，会先停止连接。删除后无法恢复。'**
  String get deleteForwardBody;

  /// No description provided for @forwardBindFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法监听 {address}（端口可能已被占用）：{reason}'**
  String forwardBindFailed(String address, String reason);

  /// No description provided for @forwardRemoteRejected.
  ///
  /// In zh, this message translates to:
  /// **'服务器拒绝在 {address} 开启远程转发（请检查端口占用或 sshd AllowTcpForwarding 配置）'**
  String forwardRemoteRejected(String address);

  /// No description provided for @forwardConnectionLost.
  ///
  /// In zh, this message translates to:
  /// **'SSH 隧道连接已断开'**
  String get forwardConnectionLost;

  /// No description provided for @forwardNoMatchesTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的转发规则'**
  String get forwardNoMatchesTitle;

  /// No description provided for @proxySection.
  ///
  /// In zh, this message translates to:
  /// **'网络代理'**
  String get proxySection;

  /// No description provided for @aiProxyTitle.
  ///
  /// In zh, this message translates to:
  /// **'AI 网络代理'**
  String get aiProxyTitle;

  /// No description provided for @aiProxySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'用于 AI 助手对话与模型列表请求'**
  String get aiProxySubtitle;

  /// No description provided for @sshProxyTitle.
  ///
  /// In zh, this message translates to:
  /// **'SSH 网络代理'**
  String get sshProxyTitle;

  /// No description provided for @sshProxySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'用于 SSH 终端连接与端口转发隧道'**
  String get sshProxySubtitle;

  /// No description provided for @proxyModeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get proxyModeSystem;

  /// No description provided for @proxyModeDirect.
  ///
  /// In zh, this message translates to:
  /// **'直连'**
  String get proxyModeDirect;

  /// No description provided for @proxyModeCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get proxyModeCustom;

  /// No description provided for @proxySystemDetected.
  ///
  /// In zh, this message translates to:
  /// **'已检测到系统代理：{endpoint}'**
  String proxySystemDetected(String endpoint);

  /// No description provided for @proxySystemNone.
  ///
  /// In zh, this message translates to:
  /// **'当前未检测到系统代理（将直接连接）'**
  String get proxySystemNone;

  /// No description provided for @proxyScheme.
  ///
  /// In zh, this message translates to:
  /// **'协议'**
  String get proxyScheme;

  /// No description provided for @proxyHost.
  ///
  /// In zh, this message translates to:
  /// **'代理地址'**
  String get proxyHost;

  /// No description provided for @proxyPort.
  ///
  /// In zh, this message translates to:
  /// **'端口'**
  String get proxyPort;

  /// No description provided for @proxyUsername.
  ///
  /// In zh, this message translates to:
  /// **'用户名（可选）'**
  String get proxyUsername;

  /// No description provided for @proxyPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码（可选）'**
  String get proxyPassword;

  /// No description provided for @proxyPasswordKeepHint.
  ///
  /// In zh, this message translates to:
  /// **'留空保持现有密码'**
  String get proxyPasswordKeepHint;

  /// No description provided for @proxyHostRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入代理地址'**
  String get proxyHostRequired;

  /// No description provided for @proxyPortInvalid.
  ///
  /// In zh, this message translates to:
  /// **'端口需为 1–65535'**
  String get proxyPortInvalid;

  /// No description provided for @proxyTest.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get proxyTest;

  /// No description provided for @proxyTesting.
  ///
  /// In zh, this message translates to:
  /// **'测试中…'**
  String get proxyTesting;

  /// No description provided for @proxyTestOk.
  ///
  /// In zh, this message translates to:
  /// **'代理连接正常（{endpoint}）'**
  String proxyTestOk(String endpoint);

  /// No description provided for @proxyTestFailed.
  ///
  /// In zh, this message translates to:
  /// **'代理连接失败：{error}'**
  String proxyTestFailed(String error);

  /// No description provided for @proxySaved.
  ///
  /// In zh, this message translates to:
  /// **'代理设置已保存'**
  String get proxySaved;

  /// No description provided for @proxyCustomNotSet.
  ///
  /// In zh, this message translates to:
  /// **'请填写并保存代理地址与端口'**
  String get proxyCustomNotSet;

  /// No description provided for @navOnion.
  ///
  /// In zh, this message translates to:
  /// **'洋葱连接'**
  String get navOnion;

  /// No description provided for @onionTitle.
  ///
  /// In zh, this message translates to:
  /// **'洋葱连接'**
  String get onionTitle;

  /// No description provided for @newOnionRoute.
  ///
  /// In zh, this message translates to:
  /// **'新建连接'**
  String get newOnionRoute;

  /// No description provided for @editOnionRoute.
  ///
  /// In zh, this message translates to:
  /// **'编辑洋葱连接'**
  String get editOnionRoute;

  /// No description provided for @searchOnionRoutes.
  ///
  /// In zh, this message translates to:
  /// **'搜索洋葱连接或节点…'**
  String get searchOnionRoutes;

  /// No description provided for @loadOnionFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法读取洋葱连接'**
  String get loadOnionFailed;

  /// No description provided for @noOnionTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有洋葱连接'**
  String get noOnionTitle;

  /// No description provided for @noOnionMessage.
  ///
  /// In zh, this message translates to:
  /// **'将多台主机串联为跳板链路（如 A → B → C），逐跳加密控制目标服务器'**
  String get noOnionMessage;

  /// No description provided for @onionNoMatchesTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的洋葱连接'**
  String get onionNoMatchesTitle;

  /// No description provided for @onionName.
  ///
  /// In zh, this message translates to:
  /// **'连接名称（可选）'**
  String get onionName;

  /// No description provided for @onionNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：生产跳板链路（留空自动按节点命名）'**
  String get onionNameHint;

  /// No description provided for @onionLocalOrigin.
  ///
  /// In zh, this message translates to:
  /// **'本机 (uessh)'**
  String get onionLocalOrigin;

  /// No description provided for @onionJumpNodes.
  ///
  /// In zh, this message translates to:
  /// **'中间节点'**
  String get onionJumpNodes;

  /// No description provided for @onionJumpNodesHint.
  ///
  /// In zh, this message translates to:
  /// **'按跳转顺序依次经过以下服务器'**
  String get onionJumpNodesHint;

  /// No description provided for @onionAddJumpNode.
  ///
  /// In zh, this message translates to:
  /// **'新增中间节点'**
  String get onionAddJumpNode;

  /// No description provided for @onionTargetNode.
  ///
  /// In zh, this message translates to:
  /// **'结束节点'**
  String get onionTargetNode;

  /// No description provided for @onionTargetNodeHint.
  ///
  /// In zh, this message translates to:
  /// **'最终建立终端会话的目标服务器'**
  String get onionTargetNodeHint;

  /// No description provided for @onionSelectTargetNode.
  ///
  /// In zh, this message translates to:
  /// **'选择结束节点'**
  String get onionSelectTargetNode;

  /// No description provided for @onionReplaceNode.
  ///
  /// In zh, this message translates to:
  /// **'更换节点'**
  String get onionReplaceNode;

  /// No description provided for @onionHopBadge.
  ///
  /// In zh, this message translates to:
  /// **'第 {index} 跳'**
  String onionHopBadge(int index);

  /// No description provided for @onionTargetBadge.
  ///
  /// In zh, this message translates to:
  /// **'终点'**
  String get onionTargetBadge;

  /// No description provided for @onionHopsCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 跳'**
  String onionHopsCount(int count);

  /// No description provided for @onionNeedJumpError.
  ///
  /// In zh, this message translates to:
  /// **'请至少新增一个中间节点'**
  String get onionNeedJumpError;

  /// No description provided for @onionNeedTargetError.
  ///
  /// In zh, this message translates to:
  /// **'请选择结束节点'**
  String get onionNeedTargetError;

  /// No description provided for @onionVisibilityHint.
  ///
  /// In zh, this message translates to:
  /// **'目标节点「{target}」仅可见来自「{lastJump}」的 SSH 连接'**
  String onionVisibilityHint(String target, String lastJump);

  /// No description provided for @onionCliPreview.
  ///
  /// In zh, this message translates to:
  /// **'等效 SSH ProxyJump 命令'**
  String get onionCliPreview;

  /// No description provided for @onionNote.
  ///
  /// In zh, this message translates to:
  /// **'备注（可选）'**
  String get onionNote;

  /// No description provided for @onionNoteHint.
  ///
  /// In zh, this message translates to:
  /// **'简短记录链路用途'**
  String get onionNoteHint;

  /// No description provided for @onionConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get onionConnect;

  /// No description provided for @onionHostMissing.
  ///
  /// In zh, this message translates to:
  /// **'链路中有主机已删除，请先编辑更新节点'**
  String get onionHostMissing;

  /// No description provided for @onionMissingHostBadge.
  ///
  /// In zh, this message translates to:
  /// **'主机已删除'**
  String get onionMissingHostBadge;

  /// No description provided for @onionCopyCommand.
  ///
  /// In zh, this message translates to:
  /// **'复制 ssh -J 命令'**
  String get onionCopyCommand;

  /// No description provided for @onionCommandCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制命令'**
  String get onionCommandCopied;

  /// No description provided for @onionPickJumpTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择中间节点（从主机卡片选择）'**
  String get onionPickJumpTitle;

  /// No description provided for @onionPickTargetTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择结束节点（从主机卡片选择）'**
  String get onionPickTargetTitle;

  /// No description provided for @onionAlreadyInChain.
  ///
  /// In zh, this message translates to:
  /// **'已在链路中'**
  String get onionAlreadyInChain;

  /// No description provided for @onionMoveUp.
  ///
  /// In zh, this message translates to:
  /// **'上移'**
  String get onionMoveUp;

  /// No description provided for @onionMoveDown.
  ///
  /// In zh, this message translates to:
  /// **'下移'**
  String get onionMoveDown;

  /// No description provided for @onionRemoveNode.
  ///
  /// In zh, this message translates to:
  /// **'移除节点'**
  String get onionRemoveNode;

  /// No description provided for @deleteOnionTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除洋葱连接“{name}”？'**
  String deleteOnionTitle(String name);

  /// No description provided for @deleteOnionBody.
  ///
  /// In zh, this message translates to:
  /// **'仅删除此链路卡片，不会影响主机列表中的服务器。'**
  String get deleteOnionBody;

  /// No description provided for @onionStartingChain.
  ///
  /// In zh, this message translates to:
  /// **'正在建立洋葱连接（共 {hops} 跳）：{route}'**
  String onionStartingChain(int hops, String route);

  /// No description provided for @onionConnectingHop.
  ///
  /// In zh, this message translates to:
  /// **'[{step}/{total}] 正在连接节点 {target}…'**
  String onionConnectingHop(int step, int total, String target);

  /// No description provided for @onionForwardingHop.
  ///
  /// In zh, this message translates to:
  /// **'[{step}/{total}] 已连接 {from}，正在经由其转发至 {to}…'**
  String onionForwardingHop(int step, int total, String from, String to);

  /// No description provided for @onionHopForwardFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法通过 {from} 转发到 {to}（请确认服务器开启 AllowTcpForwarding）：{error}'**
  String onionHopForwardFailed(String from, String to, String error);

  /// No description provided for @about.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get about;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
