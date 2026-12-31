/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2026 Blendbyte GmbH & respective contributors.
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

#import "TLOLocalization.h"

@class IRCBouncerAccount, IRCBouncerNetwork, IRCClient, IRCClientConfig;

NS_ASSUME_NONNULL_BEGIN

/* A picture of a style was drawn, or one should be drawn again */
TEXTUAL_EXTERN NSString * const TDCSettingsBridgeStylePreviewsDidChangeNotification;

/* What the Settings window (SwiftUI) needs from the rest of the app
 beyond plain preference keys, which it reads and writes itself */
@interface TDCSettingsBridge : NSObject
/* Updates (Sparkle builds only): 0 download and install, 1 only tell me, 2 don't check */
@property (class, readonly) BOOL updatesAvailable;
@property (class, readonly) BOOL licenseManagerBuiltIn; // not in the App Store build
@property (class) NSInteger updateMode;
+ (void)betaUpdatesChanged;

/* Servers chosen in the setup window, created once the main window exists */
+ (void)addServerWithConfig:(IRCClientConfig *)config browsesChannels:(BOOL)browsesChannels selects:(BOOL)selects;
+ (nullable IRCClient *)existingServerForNetwork:(IRCBouncerNetwork *)network ofAccount:(IRCBouncerAccount *)account NS_SWIFT_NAME(existingServer(for:of:));
+ (NSArray<IRCClient *> *)serversNotLinkedToBouncer;
+ (void)addBouncerWithAccount:(IRCBouncerAccount *)account networks:(NSArray<IRCBouncerNetwork *> *)networks connect:(BOOL)connect;
+ (void)addBouncerWithAccount:(IRCBouncerAccount *)account networks:(NSArray<IRCBouncerNetwork *> *)networks linkedClients:(nullable NSDictionary<NSString *, IRCClient *> *)linkedClients connect:(BOOL)connect;

/* The servers in the saved settings, before there is a world: name, channels (a count), nickname */
+ (NSArray<NSDictionary<NSString *, id> *> *)savedServerSummaries;

/* The license step of the setup window. Begin returns the license window's model,
 nil where there is nothing to do: the App Store build, or already licensed. */
+ (nullable id)beginSetupLicense;
+ (BOOL)hasTextual7License;
+ (void)checkTextual7UpgradeForSetup;
+ (void)endSetupLicense;

/* "No bouncer yet?" (not in the App Store build) */
+ (nullable NSURL *)bouncerHostingOfferURL;

/* Notifications: 0 macOS hasn't asked yet, 1 not allowed, 2 allowed */
+ (void)notificationPermissionWithCompletionHandler:(void (^)(NSInteger permission))completionHandler;
+ (void)requestNotificationPermissionWithCompletionHandler:(void (^)(void))completionHandler;
+ (void)declineNotificationPermissionForNow;

/* A preference changed: what depends on it updates */
+ (void)preferenceChangedForKey:(NSString *)key;
+ (void)preferencesChangedForKeys:(NSArray<NSString *> *)keys;

/* The setup window from the Help menu wrote a style or font directly */
+ (void)reloadStyleForSetup;

@property (class) BOOL preventSleepWhileConnected;
@property (class) BOOL keepChannelListSorted;
@property (class) NSInteger noticeDestination; // TXNoticeSendLocation
@property (class) NSInteger scrollbackVisibleLimit; // 0 the default
@property (class) BOOL developerModeEnabled;

/* Every warning turned off with "Don't ask me again" shows again */
+ (void)resetSuppressedWarnings;

/* Asks (Cancel is the default), then restarts Textual erasing its data,
 so it starts like the first time */
+ (void)resetTextualInWindow:(NSWindow *)window;

/* Colors stored as archives; nil is the default */
+ (nullable NSColor *)colorForKey:(NSString *)key;
+ (void)setColor:(nullable NSColor *)color forKey:(NSString *)key;
+ (void)resetMemberListColors;

/* The color used while a color is the default (nil): the lists' own */
+ (nullable NSColor *)defaultColorForKey:(NSString *)key;

/* Aliases: [name, commands] pairs, sorted; invalid ones aren't saved */
@property (class, copy) NSArray<NSArray<NSString *> *> *aliases;
+ (BOOL)isValidAliasName:(NSString *)name;

/* Files */
@property (class, readonly, copy, nullable) NSURL *downloadFolderURL;
+ (void)chooseDownloadFolderInWindow:(NSWindow *)window completionHandler:(void (^)(void))completionHandler;
+ (void)clearDownloadFolder;
@property (class, readonly, copy, nullable) NSString *uploadDestinationName;
+ (void)editUploadDestinationInWindow:(NSWindow *)window completionHandler:(void (^)(void))completionHandler;
@property (class) BOOL sendsLongPastesToPasteService;
@property (class) NSInteger fileTransferPortRangeStart;
@property (class) NSInteger fileTransferPortRangeEnd;

/* Advanced */
+ (void)editCustomStyleSheetInWindow:(NSWindow *)window;

/* Extensions */
@property (class, readonly, copy) NSArray<NSString *> *addonCommands;
+ (void)openAddonsFolder; // Extensions: addons (.bundle)
+ (void)openScriptsFolder; // scripts that become commands
@property (class, readonly, copy) NSArray<NSString *> *pluginPaneTitles;
+ (nullable NSView *)pluginPaneViewAtIndex:(NSUInteger)index;

/* The window closed */
+ (void)settingsWindowWillClose;
@end

@interface TDCSettingsBridge (Appearance)
/* The main window's light or dark look (nil: the Mac's), which Settings follows */
@property (class, readonly, nullable) NSAppearance *mainWindowAppearance;

/* Appearance: the styles, as dictionaries with "name", "location"
 (TPCThemeStorageLocation), "displayName", "bundled", "filename" and "selected" */
@property (class, readonly, copy) NSArray<NSDictionary<NSString *, id> *> *styles;
+ (void)selectStyleNamed:(NSString *)name location:(NSInteger)location;

/* Appearance on Automatic: the style while the Mac is dark ("" for the same) */
@property (class, copy) NSString *darkModeStyleFilename;

/* Before the main window: the current style's own property isn't loaded yet */
+ (BOOL)styleSupportsChatDisplayNamed:(NSString *)name location:(NSInteger)location;

/* A picture of the style: the bundled ones' from the app, a style of one's own
 from the chat the last time it was used (nil before) */
+ (nullable NSImage *)previewForStyleNamed:(NSString *)name location:(NSInteger)location;

/* The active style chose some settings itself: which ("time format, font"), or nil */
@property (class, readonly, copy, nullable) NSString *settingsChosenByStyle;
@property (class, readonly) BOOL styleSupportsChatDisplay;
@property (class, readonly) BOOL styleSupportsMessageSpacing;
+ (void)openStyleFilesInWindow:(NSWindow *)window;

/* Chat or Classic; changing it may ask whether to change the formats too */
+ (NSInteger)messageGroupingStyle;
+ (void)setMessageGroupingStyle:(NSInteger)messageGroupingStyle inWindow:(nullable NSWindow *)window;

/* The chat's font */
@property (class, readonly, copy) NSString *fontDescription;
@property (class, readonly) BOOL fontIsSystemFont;
@property (class, readonly) BOOL fontChosenByStyle;
+ (void)chooseFont;
+ (void)useSystemFont;
@end

@interface TDCSettingsBridge (Messages)
/* The time a format gives for 14:02:40 today plus seconds, for the sample */
+ (nullable NSString *)sampleTimeWithFormat:(NSString *)format offset:(NSTimeInterval)offset;

@property (class, readonly) BOOL timestampFormatChosenByStyle;
@property (class, readonly) BOOL nicknameFormatChosenByStyle;
@end

@interface TDCSettingsBridge (Typing)
/* Turned off while typing somewhere, "done" goes out first */
@property (class) BOOL sendTypingNotifications;

/* Every window's indicator is redrawn (or removed) at once */
@property (class) BOOL showTypingNotifications;
@end

@interface TDCSettingsBridge (Notifications)
/* The kinds of events (TXNotificationType), in groups as listed */
@property (class, readonly, copy) NSArray<NSArray<NSNumber *> *> *notificationEventGroups;

+ (NSString *)titleForNotificationEvent:(NSInteger)event;

/* "Enabled", "Sound", "Bounce Dock Icon", "Bounce Dock Icon Repeatedly",
 "Speak", "Disable While Away" */
+ (NSString *)notificationKeyForEvent:(NSInteger)event category:(NSString *)category;

@property (class, readonly, copy) NSArray<NSString *> *alertSounds;

/* "Other…" in a sound menu: an audio file copied into Textual's Sounds
 folder; the handler gets its name, or nil when cancelled */
+ (void)chooseAlertSoundInWindow:(nullable NSWindow *)window completionHandler:(void (^)(NSString * _Nullable name))completionHandler;

+ (void)openSoundsFolder;

+ (void)playAlertSound:(NSString *)name;
@end

@interface TDCSettingsBridge (Highlights)
+ (NSArray<NSDictionary<NSString *, id> *> *)highlightKeywordEntriesExcluded:(BOOL)excluded;

+ (nullable NSString *)summaryOfHighlightKeywordEntry:(NSDictionary<NSString *, id> *)entry;

/* index -1 adds one */
+ (void)editHighlightKeywordAtIndex:(NSInteger)index excluded:(BOOL)excluded inWindow:(NSWindow *)window;

+ (void)removeHighlightKeywordAtIndex:(NSInteger)index excluded:(BOOL)excluded;

/* Your nickname on the server in front, else the one for new servers */
@property (class, readonly, copy) NSString *highlightSampleNickname;

/* Words that aren't valid regular expressions, while matching by them */
@property (class, readonly, copy) NSArray<NSString *> *invalidRegularExpressionKeywords;
@end

@interface TDCSettingsBridge (Previews)
/* The sites and services previews have their own look for, by name */
@property (class, readonly, copy) NSArray<NSString *> *previewServiceNames;

+ (BOOL)previewServiceIsEnabled:(NSString *)serviceName;
+ (void)setPreviewService:(NSString *)serviceName enabled:(BOOL)enabled;

@property (class, readonly, copy) NSArray<NSString *> *previewSites;

/* NO when it isn't a site's name or is in the list already */
+ (BOOL)addPreviewSite:(NSString *)site;
+ (void)removePreviewSite:(NSString *)site;
@end

@interface TDCSettingsBridge (History)
/* Days (TPCMessageArchiveKeepPeriod): -1 off, 0 forever */
@property (class, readonly) NSInteger messageArchiveKeepPeriod;

+ (NSString *)titleForMessageArchiveKeepPeriod:(NSInteger)keepPeriod;

/* Asks first when messages would be deleted; the handler is called either way */
+ (void)changeMessageArchiveKeepPeriod:(NSInteger)keepPeriod messageCount:(NSInteger)messageCount inWindow:(NSWindow *)window completionHandler:(void (^)(void))completionHandler;

/* "48,210 messages" and "12.4 MB" */
+ (void)messageArchiveSizeWithCompletionHandler:(void (^)(NSInteger messageCount, NSString *fileSize))completionHandler;

+ (void)deleteMessageArchiveWithMessageCount:(NSInteger)messageCount inWindow:(NSWindow *)window completionHandler:(void (^)(void))completionHandler;

/* The handlers are given what to show next to the button */
/* One at a time, and it goes on while Settings is closed. The handler is
 told the state at once and at each change (fraction below 0: not known
 yet); a new handler replaces the one before. */
+ (void)importTextLogsInWindow:(NSWindow *)window;
+ (void)observeTextLogImportWithHandler:(void (^)(NSString *status, double fraction, BOOL running))handler;
+ (void)cancelTextLogImport;
+ (void)forgetTextLogImportStatus; // the result of the last one, shown until then

@property (class, readonly, copy, nullable) NSURL *transcriptFolderURL;

/* The handler is told whether a folder was chosen */
+ (void)chooseTranscriptFolderInWindow:(NSWindow *)window completionHandler:(void (^)(BOOL chosen))completionHandler;
@end

NS_ASSUME_NONNULL_END
