/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2008 - 2010 Satoshi Nakagawa <psychs AT limechat DOT net>
 * Copyright (c) 2010 - 2018 Codeux Software, LLC & respective contributors.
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

#import "TDCServerPropertiesSheetPrivate.h"
#import "TXMenuController.h"

NS_ASSUME_NONNULL_BEGIN

@class IRCBouncerAccount, IRCClient;

@class IRCTreeItem, TVCMainWindow;

@interface TXMenuController ()
@property (nonatomic, copy, nullable) NSString *pointedNickname; // Takes priority if sender of an action returns nil userInfo value

- (IBAction)emptyAction:(nullable id)sender TEXTUAL_DEPRECATED("Do not target this method");
@end

@interface TXMenuController (ServerChannelPrivate)
- (IBAction)joinChannelClicked:(nullable id)sender;

/* The network, channel or private message a mute menu item acts on */
- (nullable IRCTreeItem *)_treeItemToMuteForMenuItem:(NSMenuItem *)menuItem;
- (nullable IRCTreeItem *)_treeItemToPopOutForMenuItem:(NSMenuItem *)menuItem;

/* Add Bouncer with the address and login of a server added by hand (they're
 ticked to be linked), or from textual://add-bouncer?host=…&port=…&tls=…&user=…
 (a bouncer host's setup link: filled in only, never a password, nothing
 connects until Connect) */
- (void)addBouncerFilledInWith:(nullable IRCClient *)client linkingClients:(NSArray<IRCClient *> *)linkingClients;
- (void)addBouncerWithSetupLink:(NSString *)location;

- (IBAction)showSetupAssistant:(nullable id)sender;

/* The Edit Bouncer sheet for an account (Server › Edit Bouncer…, a bouncer's heading),
 or on another sheet (Server Properties) */
- (void)editBouncerAccount:(IRCBouncerAccount *)account;
- (void)editBouncerAccount:(IRCBouncerAccount *)account inWindow:(nullable NSWindow *)window;
- (void)editBouncerAccount:(IRCBouncerAccount *)account inWindow:(nullable NSWindow *)window showingNetworks:(BOOL)showingNetworks; // its networks in view (to add some)

/* Check for New Networks (Server menu, a bouncer's heading): asks the bouncer
 through a connected server, then shows its networks in Edit Bouncer */
- (void)checkBouncerAccountForNewNetworks:(IRCBouncerAccount *)account inWindow:(TVCMainWindow *)window;
@end

@interface TXMenuController (MembersPrivate)
- (void)memberInChannelViewDoubleClicked:(nullable id)sender;
- (void)memberInMemberListDoubleClicked:(nullable id)sender;

- (IBAction)memberBanAccountFromChannel:(nullable id)sender; // by services account (ACCOUNTEXTBAN)
- (IBAction)memberQuietInChannel:(nullable id)sender; // the quiet list, where +q isn't a status
- (IBAction)memberSearchMessages:(nullable id)sender; // Search Everywhere with from:nickname

/* Files dropped or pasted: a sheet says what can be done with them there
 and nothing is sent without it. On the chat view or the input field the
 selection decides (a private message sends to its nickname); in the member
 list, the member in that row. */
- (void)answerDroppedFiles:(NSArray<NSString *> *)files;
- (void)answerPastedPictureOnPasteboard:(NSPasteboard *)pasteboard; // uploaded where the network offers it
- (void)memberSendDroppedFiles:(NSArray<NSString *> *)files row:(NSUInteger)row;
- (void)answerDroppedFiles:(NSArray<NSString *> *)files onClient:(IRCClient *)client inChannel:(nullable IRCChannel *)channel;
- (void)sendDroppedFiles:(NSArray<NSString *> *)files toMember:(IRCChannelUser *)member onClient:(IRCClient *)client inChannel:(nullable IRCChannel *)channel;
@end

@interface TXMenuController (WindowPrivate)
- (void)populateNavigationChannelList;

- (IBAction)performNavigationAction:(nullable id)sender;

- (void)navigateToTreeItemAtURL:(NSURL *)url;
- (void)navigateToTreeItemWithIdentifier:(NSString *)identifier;
- (void)navigateToTreeItem:(IRCTreeItem *)item;
@end

@interface TXMenuController (AppPrivate)
- (IBAction)openHelpMenuItem:(nullable id)sender;

#if TEXTUAL_BUILT_WITH_LICENSE_MANAGER == 1
- (void)manageLicense:(nullable id)sender activateLicenseKeyWithURL:(NSURL *)licenseKeyURL;

- (void)manageLicense:(nullable id)sender activateLicenseKey:(nullable NSString *)licenseKey;
- (void)manageLicense:(nullable id)sender activateLicenseKey:(nullable NSString *)licenseKey licenseKeyPassedByArgument:(BOOL)licenseKeyPassedByArgument;
#endif

- (void)toggleMuteOnNotificationsShortcutOn:(BOOL)toggleOn;
- (void)toggleMuteOnNotificationSoundsShortcutOn:(BOOL)toggleOn;
@end

@interface TXMenuController (SheetsPrivate)
- (void)memberChangeColor:(NSString *)nickname;

- (void)showServerPropertiesSheetForClient:(IRCClient *)client withSelection:(TDCServerPropertiesSheetSelection)selection context:(nullable id)context;

@end

@interface TXMenuControllerMainWindowProxy : NSObject
- (IBAction)showWelcomeSheet:(nullable id)sender;
@end

NS_ASSUME_NONNULL_END
