/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2008 - 2010 Satoshi Nakagawa <psychs AT limechat DOT net>
 * Copyright (c) 2010 - 2020 Codeux Software, LLC & respective contributors.
 *       Please see Acknowledgements.pdf for additional information.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 *
 *  * Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *  * Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 *  * Neither the name of Textual, "Codeux Software, LLC", nor the
 *    names of its contributors may be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
 * ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
 * DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
 * OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
 * HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
 * OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
 * SUCH DAMAGE.
 *
 *********************************************************************** */

NS_ASSUME_NONNULL_BEGIN

@class IRCClient, IRCChannel, IRCChannelUser;

/* MT = Menu Tags.
 Each enum holds integers for different menu items so
 that they can be referenced programatically. */
/* For submenu tags, we take the tag of the parent,
 add four zeros to the end, then start from there. */
enum
{
	/* Main menu */
	MTMainMenuApp = 1,
	MTMainMenuFile = 2,
	MTMainMenuEdit = 3,
	MTMainMenuView = 4,
	MTMainMenuServer = 5,
	MTMainMenuChannel = 6,
	MTMainMenuQuery = 7,
	MTMainMenuNavigate = 8,
	MTMainMenuWindow = 9,
	MTMainMenuHelp = 10,

	/* Main menu - App menu */
	MTMMAppAboutApp = 100, // "About Textual"
	MTMMAppAboutAppSeparator = 101, // "-"
	MTMMAppPreferences = 102, // "Preferences…"
	MTMMAppManageLicense = 103, // "Manage License…"
//	MTMMAppInAppPurchase = 104, // "In-app Purchase…"
	MTMMAppCheckForUpdates = 105, // "Check for Updates…"
	MTMMAppCheckForUpdatesSeparator = 106, // "-"
	MTMMAppServices = 107, // "Services"
	MTMMAppServicesSeparator = 108, // "-"
	MTMMAppHideApp = 109, // "Hide Textual"
	MTMMAppHideOthers = 110, // "Hide Others"
	MTMMAppShowAll = 111, // "Show All"
	MTMMAppShowAllSeparator = 112, // "-"
	MTMMAppQuitApp = 113, // "Quit Textual"

	/* Main menu - File menu */
	MTMMFileDisableAllNotifications = 200, // "Mute Notifications"
	MTMMFileDisableAllNotificationSounds = 201, // "Mute Sounds"
	MTMMFileDisableAllNotificationSoundsSeparator = 202, // "-"
	MTMMFilePrint = 203, // "Print"
	MTMMFilePrintSeparator = 204, // "-"
	MTMMFileCloseWindow = 205, // "Close Window"
	MTMMFileImportFromEarlierVersion = 206, // "Import Settings from Textual 7…"
	MTMMFileImportFromEarlierVersionSeparator = 207, // "-"
	MTMMFileRemoveEarlierVersionData = 208, // "Remove Textual 7 Data…"

	/* Main menu - Edit menu */
	MTMMEditUndo = 300, // "Undo"
	MTMMEditRedo = 301, // "Redo"
	MTMMEditRedoSeparator = 302, // "-"
	MTMMEditCut = 303, // "Cut"
	MTMMEditCopy = 304, // "Copy"
	MTMMEditPaste = 305, // "Paste"
	MTMMEditDelete = 306, // "Delete"
	MTMMEditSelectAll = 307, // "Select All"
	MTMMEditSelectAllSeparator = 308, // "-"
	MTMMEditFindMenu = 309, // "Find"
	MTMMEditFindMenuFind = 3090000, // "Search…" (the selected channel)
	MTMMEditFindMenuFindNext = 3090001, // "Next Result"
	MTMMEditFindMenuFindPrevious = 3090002, // "Previous Result"
	MTMMEditFindMenuSearchEverywhere = 3090003, // "Search Everywhere…"

	/* Main menu - View menu */
	MTMMViewMarkScrollback = 400, // "Add Marker"
	MTMMViewScrollbackMarker = 401, // "Go to Marker"
	MTMMViewScrollbackMarkerSeparator = 402, // "-"
	MTMMViewMarkAllAsRead = 403, // "Mark All as Read"
	MTMMViewClearScrollback = 404, // "Clear Messages"
	MTMMViewClearScrollbackSeparator = 405, // "-"
	MTMMViewIncreaseFontSize = 406, // "Increase Font Size"
	MTMMViewDecreaseFontSize = 407, // "Decrease Font Size"
	MTMMViewDecreaseFontSizeSeparator = 408, // "-"
	MTMMViewToggleFullscreen = 409, // "Enter Full Screen"

	/* Main menu - Server menu */
	MTMMServerConnect = 500, // "Connect"
	MTMMServerConnectWithoutProxy = 501, // "Connect Without Proxy"
	MTMMServerDisconnect = 502, // "Disconnect"
	MTMMServerCancelReconnect = 503, // "Cancel Reconnect"
	MTMMServerCancelReconnectSeparator = 504, // "-"
	MTMMServerChannelList = 505, // "Browse Channels…"
	MTMMServerChangeNickname = 506, // "Change Nickname…"
	MTMMServerChangeNicknameSeparator = 507, // "-"
	MTMMServerAddServer = 508, // "Add Server…"
	MTMMServerDuplicateServer = 509, // "Duplicate Server"
	MTMMServerDeleteServer = 510, // "Delete Server…"
	MTMMServerDeleteServerSeparator = 511, // "-"
	MTMMServerAddChannel = 512, // "Add Channel…"
	MTMMServerAddChannelSeparator = 513, // "-"
	MTMMServerServerProperties = 514, // "Server Properties…"
	MTMMServerMuteNetwork = 515, // "Mute Network"
	MTMMServerOpenInNewWindow = 516, // "Open in New Window"
	MTMMServerAddBouncer = 517, // "Add Bouncer…"
	MTMMServerEditBouncer = 518, // "Edit Bouncer…"
	MTMMServerCheckForNewNetworks = 519, // "Check for New Networks"

	/* Main menu - Channel menu */
	MTMMChannelJoinChannel = 600, // "Join Channel"
	MTMMChannelLeaveChannel = 601, // "Leave Channel"
	MTMMChannelLeaveChannelSeparator = 602, // "-"
	MTMMChannelAddChannel = 603, // "Add Channel…"
	MTMMChannelDeleteChannel = 604, // "Delete Channel…"
	MTMMChannelDeleteChannelSeparator = 605, // "-"
	MTMMChannelViewLogs = 606, // "Show Logs in Finder"
	MTMMChannelViewLogsSeparator = 607, // "-"
	MTMMChannelModifyTopic = 608, // "Edit Topic…"
	MTMMChannelModesMenu = 609, // "Modes"
	MTMMChannelModesMenuAddModerated = 6090000, // "Moderated (+m)"
	MTMMChannelModesMenuRemoveModerated = 6090001, // "Unmoderated (-m)"
	MTMMChannelModesMenuAddInviteOnly = 6090002, // "Invite Only (+i)"
	MTMMChannelModesMenuRemoveInviteOnly = 6090003, // "Anyone Can Join (-i)"
	MTMMChannelModesMenuManageAllModes = 6090004, // "Edit Modes…"
	MTMMChannelModesMenuSeparator = 610, // "-"
	MTMMChannelListOfBans = 611, // "Bans…"
	MTMMChannelListOfBanExceptions = 612, // "Ban Exceptions…"
	MTMMChannelListOfInviteExceptions = 613, // "Invite Exceptions…"
	MTMMChannelListOfQuiets = 614, // "Quiets…"
	MTMMChannelListOfQuietsSeparator = 615, // "-"
	MTMMChannelChannelProperties = 616, // "Channel Properties…"
	MTMMChannelChannelPropertiesSeparator = 617, // "-"
	MTMMChannelCopyUniqueIdentifier = 618, //
	MTMMChannelMuteChannel = 650, // "Mute Channel"
	MTMMChannelOpenInNewWindow = 651, // "Open in New Window"

	/* Main menu - Query menu */
	MTMMQueryCloseQuery = 1800, // "Close Query"
	MTMMQueryCloseQuerySeparator = 1801, // "-"
	MTMMQueryQueryLogs = 1802, // "Show Logs in Finder"
	MTMMQueryMuteQuery = 1803, // "Mute Conversation"
	MTMMQueryOpenInNewWindow = 1804, // "Open in New Window"
	MTMMQueryProperties = 1805, // "Properties…"

	/* Main menu - Navigation menu */
	MTMMNavigationServersMenu = 700, // "Servers"
	MTMMNavigationServersMenuNextServer = 7000000, // "Next Server"
	MTMMNavigationServersMenuPreviousServer = 7000001, // "Previous Server"
	MTMMNavigationServersMenuPreviousServerSeparator = 7000002, // "-"
	MTMMNavigationServersMenuNextActiveServer = 7000003, // "Next Active Server"
	MTMMNavigationServersMenuPreviousActiveServer = 7000004, // "Previous Active Server"
	MTMMNavigationChannelsMenu = 701, // "Channels"
	MTMMNavigationChannelsMenuNextChannel = 7010000, // "Next Channel"
	MTMMNavigationChannelsMenuPreviousChannel = 7010001, // "Previous Channel"
	MTMMNavigationChannelsMenuPreviousChannelSeparator = 7010002, // "-"
	MTMMNavigationChannelsMenuNextActiveChannel = 7010003, // "Next Active Channel"
	MTMMNavigationChannelsMenuPreviousActiveChannel = 7010004, // "Previous Active Channel"
	MTMMNavigationChannelsMenuPreviousActiveChannelSeparator = 7010005, // "-"
	MTMMNavigationChannelsMenuNextUnreadChannel = 7010006, // "Next Unread Channel"
	MTMMNavigationChannelsMenuPreviousUnreadChannel = 7010007, // "Previous Unread Channel"
	MTMMNavigationChannelsMenuNextImportantChannel = 7010008, // "Next Important Channel"
	MTMMNavigationChannelsMenuSeparator = 702, // "-"
	MTMMNavigationMoveBackward = 703, // "Back"
	MTMMNavigationMoveForward = 704, // "Forward"
	MTMMNavigationMoveForwardSeparator = 705, // "-"
	MTMMNavigationPreviousSelection = 706, // "Previous Selection"
	MTMMNavigationPreviousSelectionSeparator = 707, // "-"
	MTMMNavigationNextHighlight = 708, // "Next Highlight"
	MTMMNavigationPreviousHighlight = 709, // "Previous Highlight"
	MTMMNavigationPreviousHighlightSeparator = 710, // "-"
	MTMMNavigationJumpToCurrentSession = 711, // "Jump to Current Session"
	MTMMNavigationJumpToPresent = 712, // "Jump to Present"
	MTMMNavigationJumpToPresentSeparator = 713, // "-"
	MTMMNavigationChannelList = 714, // "Go to Channel"
	MTMMNavigationChannelListSeparator = 715, // "-"
	MTMMNavigationSearchChannels = 716, // "Search channels…"

	/* Main menu - Window menu */
	MTMMWindowMinimize = 800, // "Minimize"
	MTMMWindowZoom = 801, // "Zoom"
	MTMMWindowZoomSeparator = 802, // "-"
	MTMMWindowToggleVisibilityOfMemberList = 803, // "Show/Hide Member List" (in View)
	MTMMWindowToggleVisibilityOfServerList = 804, // "Show/Hide Server List" (in View)
	MTMMWindowToggleWindowAppearance = 805, // "Appearance" (in View; was "Toggle Window Appearance")
	MTMMWindowToggleWindowAppearanceSystem = 8050000, // "System"
	MTMMWindowToggleWindowAppearanceLight = 8050001, // "Light"
	MTMMWindowToggleWindowAppearanceDark = 8050002, // "Dark"
	MTMMWindowToggleWindowAppearanceSeparator = 806, // "-" (in View)
	MTMMWindowSortChannelList = 807, // "Sort Channels by Name" (in View)
	MTMMWindowSortChannelListSeparator = 808, // "-" (in View)
	MTMMWindowCenterWindow = 809, // "Center Window" (no longer in the menu)
	MTMMWindowResetWindowToDefaultSize = 810, // "Reset Window to Default Size"
	MTMMWindowResetWindowToDefaultSizeSeparator = 811, // "-"
	MTMMWindowMainWindow = 812, // "Main Window"
	MTMMWindowOpenInNewWindow = 820, // "Open in New Window"
	MTMMWindowGroupServersByBouncer = 821, // "Group Servers by Bouncer"
	MTMMWindowAddressBook = 813, // "Address Book"
	MTMMWindowIgnoreList = 814, // "Ignore List"
	MTMMWindowViewLogs = 815, // "Show All Logs in Finder"
	MTMMWindowHighlightList = 816, // "Mentions" (was "Highlight List")
	MTMMWindowFileTransfers = 817, // "File Transfers"
	MTMMWindowFileTransfersSeparator = 818, // "-"
	MTMMWindowBrightAllToFront = 819, // "Bring All to Front"

	/* Main menu - Help menu */
	MTMMHelpTextualHelp = 911, // "Textual Help"
	MTMMHelpKeyboardShortcuts = 912, // "Keyboard Shortcuts"
	MTMMHelpWhatsNew = 913, // "What's New in Textual 8"
	MTMMHelpSetupAssistant = 918, // "Setup Assistant…"
	MTMMHelpWhatsNewSeparator = 914, // "-"
	MTMMHelpReportBug = 915, // "Report a Bug…"
	MTMMHelpIdeasAndQuestions = 916, // "Ideas & Questions"
	MTMMHelpContactSupport = 917, // "Contact Support"
	MTMMHelpConnectToHelpChannel = 907, // "Join #textual on Libera.Chat"
	MTMMHelpConnectToTestingChannelSeparator = 909, // "-"
	MTMMHelpPrivacyPolicy = 902, // "Privacy Policy"
	MTMMHelpLicenseAgreement = 901, // "Terms"
	MTMMHelpAcknowledgements = 900, // "Acknowledgements"
	MTMMHelpAcknowledgementsSeparator = 918, // "-"
	/* No longer in the menu (Textual 8 has the documentation instead) */
	MTMMHelpPrivacyPolicySeparator = 903,
	MTMMHelpFrequentlyAskedQuestions = 904,
	MTMMHelpKnowledgeBaseMenu = 905,
	MTMMHelpKBMenuKnowledgeBaseHome = 9050000,
	MTMMHelpKBMenuKnowledgeBaseHomeSeparator = 9050001,
	MTMMHelpKBMenuCommandReference = 9050005,
	MTMMHelpKBMenuFeatureRequests = 9050006,
	MTMMHelpKBMenuKeyboardShortcuts = 9050007,
	MTMMHelpKBMenuMemoryManagement = 9050008,
	MTMMHelpKBMenuNetworkTimeouts = 9050016,
	MTMMHelpKBMenuTextFormatting = 9050009,
	MTMMHelpKBMenuStylingInformation = 9050010,
	MTMMHelpKBMenuStylingInformationSeparator = 9050011,
	MTMMHelpKBMenuConnectingWithCertificate = 9050012,
	MTMMHelpKBMenuConnectingToBouncer = 9050013,
	MTMMHelpKBMenuConnectingToBouncerSeparator = 9050014,
	MTMMHelpKBMenuDCCFileTransferInformation = 9050015,
	MTMMHelpKnowledgeBaseMenuSeparator = 906,
	MTMMHelpConnectToTestingChannel = 908,
	MTMMHelpAdvancedMenu = 910, // "Advanced"
	MTMMHelpAdvancedMenuEnableDeveloperMode = 9100000, // "Enable Developer Mode"
	MTMMHelpAdvancedMenuEnableDeveloperModeSeparator = 9100001, // "-"
	MTMMHelpAdvancedMenuHiddenPreferences = 9100002, // "Hidden Preferences…"
	MTMMHelpAdvancedMenuHiddenPreferencesSeparator = 9100003, // "-"
	MTMMHelpAdvancedMenuExportPreferences = 9100004, // "Export Preferences"
	MTMMHelpAdvancedMenuImportPreferences = 9100005, // "Import Preferences"
	MTMMHelpAdvancedMenuImportPreferencesSeparator = 9100006, // "-"
	MTMMHelpAdvancedMenuResetDontAskMeWarnings = 9100007, // "Reset 'Don't Ask Me' Warnings"

	/* WebKit channel name menu */
	MTWKChannelNameJoinChannel = 1000, // "Join Channel"

	/* WebKit URL menu */
	MTWKURLCopyURL = 1100, // "Copy Link"
	MTWKURLOpenURL = 1101, // "Open Link"

	/* WebKit general menu */
	MTWKGeneralChangeNickname = 1200, // "Change Nickname…"
	MTWKGeneralChangeNicknameSeparator = 1201, // "-"
	MTWKGeneralSearchWithGoogle = 1202, // "Search With Google"
	MTWKGeneralLookUpInDictionary = 1203, // "Look Up In Dictionary"
	MTWKGeneralLookUpInDictionarySeparator = 1204, // "-"
	MTWKGeneralCopy = 1205, // "Copy"
	MTWKGeneralPaste = 1206, // "Paste"
	MTWKGeneralPasteSeparator = 1207, // "-"
	MTWKGeneralQueryLogs = 1208, // "Show Logs in Finder"
	MTWKGeneralChannelMenu = 1209, // "Channel"

	/* Main window segmented controller (no longer used) */
	MTMainWindowSegmentedControllerAddServer = 1300, // "Add Server…"
	MTMainWindowSegmentedControllerAddServerSeparator = 1301, // "-"
	MTMainWindowSegmentedControllerAddChannel = 1302, // "Add Channel…"

	/* Empty server list menu */
	MTMainWindowServerListAddServer = 1400, // "Add Server…"
	MTMainWindowServerListAddBouncer = 1401, // "Add Bouncer…"

	/* User context menu */
	MTUserControlsLowestTag = 1600,
	MTUserControlsHighestTag = 1699,

	MTUserControlsAddIgnore = 1600, // "Add Ignore"
	MTUserControlsModifyIgnore = 1601, // "Modify Ignore"
	MTUserControlsRemoveIgnore = 1602, // "Remove Ignore"
	MTUserControlsRemoveIgnoreSeparator = 1603, // "-"
	MTUserControlsInviteTo = 1604, // "Invite to…"
	MTUserControlsInviteToSeparator = 1605, // "-"
	MTUserControlsGetInfo = 1606, // "Get Info (Whois)"
	MTUserControlsPrivateMessage = 1607, // "Send Private Message"
	MTUserControlsPrivateMessageSeparator = 1608, // "-"
	MTUserControlsGiveOp = 1609, // "Give Op (+o)"
	MTUserControlsGiveHalfop = 1610, // "Give Halfop (+h)"
	MTUserControlsGiveVoice = 1611, // "Give Voice (+v)"
	MTUserControlsAllModesGiven = 1612, // "All Modes Given"
	MTUserControlsAllModesGivenSeparator = 1613, // "-"
	MTUserControlsTakeOp = 1614, // "Take Op (-o)"
	MTUserControlsTakeHalfop = 1615, // "Take Halfop (-h)"
	MTUserControlsTakeVoice = 1616, // "Take Voice (-v)"
	MTUserControlsAllModesTaken = 1617, // "All Modes Taken"
	MTUserControlsAllModesTakenSeparator = 1618, // "-"
	MTUserControlsBan = 1619, // "Ban"
	MTUserControlsKick = 1620, // "Kick"
	MTUserControlsBanAndKick = 1621, // "Ban and Kick"
	MTUserControlsBanAndKickSeparator = 1622, // "-"
	MTUserControlsClientToClientMenu = 1623, // "Client-to-Client"
	MTUserControlsClientToClientMenuSendFile = 16230000, // "Send File…"
	MTUserControlsClientToClientMenuSendFileSeparator = 16230001, // "-"
	MTUserControlsClientToClientMenuLag = 16230002, // "Lag (PING)"
	MTUserControlsClientToClientMenuLocalTime = 16230003, // "Local Time (TIME)"
	MTUserControlsClientToClientMenuLocalTimeSeparator = 16230004, // "-"
	MTUserControlsClientToClientMenuClientInformation = 16230005, // "Client Information (CLIENTINFO)"
	MTUserControlsClientToClientMenuClientVersion = 16230006, // "Client Version (VERSION)"
	MTUserControlsClientToClientMenuClientVersionSeparator = 16230007, // "-"
	MTUserControlsClientToClientMenuUserInformationFinger = 16230008, // "User Information (FINGER)"
	MTUserControlsClientToClientMenuUserInformationUserinfo = 16230009, // "User Information (USERINFO)"
	MTUserControlsIRCOperatorMenu = 1624, // "IRC Operator"
	MTUserControlsIRCOperatorMenuSetVirtualHost = 16240000, // "Set Virtual Host (vHost)"
	MTUserControlsIRCOperatorMenuSetVirtualHostSeparator = 16240001, // "-"
	MTUserControlsIRCOperatorMenuKillFromServer = 16240002, // "Kill from Server"
	MTUserControlsIRCOperatorMenuShunOnServer = 16240003, // "Shun on Server"
	MTUserControlsIRCOperatorMenuBanFromServer = 16240004, // "Ban from Server (G:Line)"
	MTUserControlsGiveOwner = 1625, // "Give Owner (+q)"
	MTUserControlsTakeOwner = 1626, // "Take Owner (-q)"
	MTUserControlsDontPreviewLinks = 1627, // "Don't Preview Links from …"
	MTUserControlsBanAccount = 1628, // "Ban Account …"
	MTUserControlsIgnoreAccount = 1629, // "Ignore Account …"
	MTUserControlsQuiet = 1630, // "Quiet"
	MTUserControlsSearchMessages = 1631, // "Search Messages from …"

	/* Dock menu */
	MTDockMenuDisableAllNotifications = 1700, // "Mute Notifications"
	MTDockMenuDisableAllNotificationSounds = 1701, // "Mute Sounds"
};

@interface TXMenuController : NSObject
@property (readonly, strong) NSMenu *channelViewChannelNameMenu;
@property (readonly, strong) NSMenu *channelViewGeneralMenu;
@property (readonly, strong) NSMenu *channelViewURLMenu;

@property (readonly, strong) NSMenu *dockMenu;

@property (readonly, weak) NSMenu *mainMenuNavigationChannelListMenu;
@property (readonly, weak) NSMenu *mainMenuChannelMenu;
@property (readonly, weak) NSMenu *mainMenuQueryMenu;
@property (readonly, weak) NSMenuItem *mainMenuChannelMenuItem;
@property (readonly, weak) NSMenuItem *mainMenuQueryMenuItem;
@property (readonly, weak) NSMenuItem *mainMenuServerMenuItem;

@property (readonly, strong) NSMenu *mainWindowSegmentedControllerCellMenu; // no longer used: nil

@property (readonly, strong) NSMenu *serverListNoSelectionMenu;

@property (readonly, strong) NSMenu *userControlMenu;

@property (readonly, weak) IRCClient *selectedClient;
@property (readonly, weak) IRCChannel *selectedChannel;
@end

@interface TXMenuController (Edit)
- (IBAction)copy:(nullable id)sender;
- (IBAction)paste:(nullable id)sender;

- (IBAction)print:(nullable id)sender;

- (IBAction)clearScrollback:(nullable id)sender;

- (IBAction)decreaseLogFontSize:(nullable id)sender;
- (IBAction)increaseLogFontSize:(nullable id)sender;

- (IBAction)gotoScrollbackMarker:(nullable id)sender;
- (IBAction)markScrollback:(nullable id)sender;
- (IBAction)showFindPrompt:(nullable id)sender;

- (IBAction)lookUpInDictionary:(nullable id)sender;
- (IBAction)searchGoogle:(nullable id)sender;
- (IBAction)copyLogAsHtml:(nullable id)sender;
- (IBAction)openWebInspector:(nullable id)sender TEXTUAL_DEPRECATED("Does nothing. Use Inspect Element in the chat view's context menu");
@end

@interface TXMenuController (ServerChannel)
- (IBAction)addChannel:(nullable id)sender;
- (IBAction)deleteChannel:(nullable id)sender;

- (IBAction)addServer:(nullable id)sender;
- (IBAction)addBouncer:(nullable id)sender;
- (IBAction)editBouncer:(nullable id)sender;
- (IBAction)checkBouncerForNewNetworks:(nullable id)sender;
- (IBAction)duplicateServer:(nullable id)sender;
- (IBAction)deleteServer:(nullable id)sender;

- (IBAction)joinChannel:(nullable id)sender;
- (IBAction)leaveChannel:(nullable id)sender;
- (IBAction)toggleMute:(nullable id)sender;
- (IBAction)openInNewWindow:(nullable id)sender; // a pop-out window

- (IBAction)connect:(nullable id)sender;
- (IBAction)connectBypassingProxy:(nullable id)sender;

- (IBAction)disconnect:(nullable id)sender;
- (IBAction)cancelReconnection:(nullable id)sender;

- (IBAction)openChannelLogs:(nullable id)sender;
- (IBAction)openLogLocation:(nullable id)sender;
- (IBAction)showChannelBanExceptionList:(nullable id)sender;
- (IBAction)showChannelBanList:(nullable id)sender;
- (IBAction)showChannelInviteExceptionList:(nullable id)sender;
- (IBAction)showChannelQuietList:(nullable id)sender;
- (IBAction)showServerChannelList:(nullable id)sender;

- (IBAction)toggleChannelInviteMode:(nullable id)sender;
- (IBAction)toggleChannelModerationMode:(nullable id)sender;

- (IBAction)copyUniqueIdentifier:(nullable id)sender;

- (IBAction)copyUrl:(nullable id)sender;
- (IBAction)openUrl:(nullable id)sender;
@end

@interface TXMenuController (Members)
- (NSArray<IRCChannelUser *> *)selectedMembers:(nullable id)sender;
- (NSArray<NSString *> *)selectedMembersNicknames:(nullable id)sender;
- (void)deselectMembers:(nullable id)sender;

- (IBAction)memberAddIgnore:(nullable id)sender;
- (IBAction)memberToggleInlineMediaIgnore:(nullable id)sender;
- (IBAction)memberModifyIgnore:(nullable id)sender;
- (IBAction)memberRemoveIgnore:(nullable id)sender;

- (IBAction)memberBanFromChannel:(nullable id)sender;
- (IBAction)memberKickFromChannel:(nullable id)sender;
- (IBAction)memberKickbanFromChannel:(nullable id)sender;

- (IBAction)memberModeGiveHalfop:(nullable id)sender;
- (IBAction)memberModeGiveOp:(nullable id)sender;
- (IBAction)memberModeGiveOwner:(nullable id)sender;
- (IBAction)memberModeGiveVoice:(nullable id)sender;
- (IBAction)memberModeTakeHalfop:(nullable id)sender;
- (IBAction)memberModeTakeOp:(nullable id)sender;
- (IBAction)memberModeTakeOwner:(nullable id)sender;
- (IBAction)memberModeTakeVoice:(nullable id)sender;

- (IBAction)memberSendCTCPClientInfo:(nullable id)sender;
- (IBAction)memberSendCTCPFinger:(nullable id)sender;
- (IBAction)memberSendCTCPPing:(nullable id)sender;
- (IBAction)memberSendCTCPTime:(nullable id)sender;
- (IBAction)memberSendCTCPUserinfo:(nullable id)sender;
- (IBAction)memberSendCTCPVersion:(nullable id)sender;

- (IBAction)memberSendFileRequest:(nullable id)sender;
- (IBAction)memberSendWhois:(nullable id)sender;

- (IBAction)memberBanFromServer:(nullable id)sender;
- (IBAction)memberKillFromServer:(nullable id)sender;
- (IBAction)memberShunOnServer:(nullable id)sender;

- (IBAction)memberStartPrivateMessage:(nullable id)sender;
- (IBAction)showFileTransfersWindow:(nullable id)sender;
- (IBAction)showSetVhostPrompt:(nullable id)sender;
@end

@interface TXMenuController (Window)
- (IBAction)closeWindow:(nullable id)sender;

- (IBAction)markAllAsRead:(nullable id)sender;

- (IBAction)jumpToCurrentSession:(nullable id)sender;
- (IBAction)jumpToPresent:(nullable id)sender;

- (IBAction)onNextHighlight:(nullable id)sender;
- (IBAction)onPreviousHighlight:(nullable id)sender;

- (IBAction)centerMainWindow:(nullable id)sender TEXTUAL_DEPRECATED("Unused; will be removed in a future version");
- (IBAction)resetMainWindowFrame:(nullable id)sender;
- (IBAction)showMainWindow:(nullable id)sender;

- (IBAction)sortChannelListNames:(nullable id)sender;
- (IBAction)toggleGroupingServersByBouncer:(nullable id)sender;

- (IBAction)toggleFullscreen:(nullable id)sender;
@end

@interface TXMenuController (App)
- (IBAction)contactSupport:(nullable id)sender;

- (IBAction)connectToTextualHelpChannel:(nullable id)sender;
- (IBAction)connectToTextualTestingChannel:(nullable id)sender; // No longer in the Help menu
- (IBAction)reportBug:(nullable id)sender;

- (IBAction)exportPreferences:(nullable id)sender;
- (IBAction)importPreferences:(nullable id)sender;

- (IBAction)importSettingsFromTextual7:(nullable id)sender;
- (IBAction)removeEarlierVersionData:(nullable id)sender;

- (IBAction)openStandaloneStoreWebpage:(nullable id)sender;;

- (IBAction)openAcknowledgements:(nullable id)sender;

- (IBAction)toggleMainWindowAppearance:(nullable id)sender;
- (IBAction)changeMainWindowAppearance:(nullable id)sender; // the sender's tag: System, Light or Dark
- (IBAction)resetMainWindowAppearance:(nullable id)sender;

- (IBAction)toggleDeveloperMode:(nullable id)sender;

- (IBAction)toggleServerListVisibility:(nullable id)sender;
- (IBAction)toggleMemberListVisibility:(nullable id)sender;

- (IBAction)toggleMuteOnNotifications:(nullable id)sender;
- (IBAction)toggleMuteOnNotificationSounds:(nullable id)sender;

- (IBAction)manageLicense:(nullable id)sender;
- (IBAction)forceReloadTheme:(nullable id)sender;

- (IBAction)checkForUpdates:(nullable id)sender;

- (IBAction)resetDoNotAskMePopupWarnings:(nullable id)sender;
@end

@interface TXMenuController (Sheets)
- (IBAction)memberSendInvite:(nullable id)sender;

- (IBAction)showAboutWindow:(nullable id)sender;
- (IBAction)showAddressBook:(nullable id)sender;
- (IBAction)showChannelModifyModesSheet:(nullable id)sender;
- (IBAction)showChannelModifyTopicSheet:(nullable id)sender;
- (IBAction)showChannelPropertiesSheet:(nullable id)sender;
- (IBAction)showChannelSpotlightWindow:(nullable id)sender;
- (IBAction)showHiddenPreferences:(nullable id)sender;
- (IBAction)showIgnoreList:(nullable id)sender;
- (IBAction)showNotificationPreferences:(nullable id)sender;
- (IBAction)showPreferencesWindow:(nullable id)sender;
- (IBAction)showServerChangeNicknameSheet:(nullable id)sender;
- (IBAction)showMentions:(nullable id)sender;
- (IBAction)showServerHighlightList:(nullable id)sender; // opens Mentions
- (IBAction)showServerPropertiesSheet:(nullable id)sender;
- (IBAction)showStylePreferences:(nullable id)sender;
- (IBAction)showWelcomeSheet:(nullable id)sender;
@end

NS_ASSUME_NONNULL_END
