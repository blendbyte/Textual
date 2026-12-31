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

#import "NSObjectHelperPrivate.h"
#import "IRCAddressBook.h"
#import "IRCClientConfig.h"
#import "IRCClientPrivate.h"
#import "IRCChannelPrivate.h"
#import "IRCChannelMode.h"
#import "IRCChannelUser.h"
#import "IRCExtrasPrivate.h"
#import "IRCISupportInfo.h"
#import "IRCUser.h"
#import "IRCWorldPrivate.h"
#import "TVCBasicTableView.h"
#import "TVCLogController.h"
#import "TVCLogViewPrivate.h"
#import "TVCLogViewInternalWK2.h"
#import "TVCMemberList.h"
#import "TVCMainWindowPrivate.h"
#import "TVCMainWindowSplitView.h"
#import "TVCMainWindowTextView.h"
#import "TLOLicenseManagerPrivate.h"
#import "TLOLocalization.h"
#import "TLOpenLink.h"
#import "TDCAlert.h"
#import "TDCChannelInviteSheetPrivate.h"
#import "TDCChannelModifyModesSheetPrivate.h"
#import "TDCChannelModifyTopicSheetPrivate.h"
#import "TDCChannelPropertiesSheetPrivate.h"
#import "TDCChannelSpotlightControllerPrivate.h"
#import "TDCFileTransferDialogPrivate.h"
#import "TDCInputPrompt.h"
#import "TDCLicenseManagerDialogPrivate.h"
#import "TDCNicknameColorSheetPrivate.h"
#import "TDCServerChangeNicknameSheetPrivate.h"
#import "TDCServerPropertiesSheetPrivate.h"
#import "TPCLegacyImportPrivate.h"
#import "TPCApplicationInfo.h"
#import "TPCPathInfoPrivate.h"
#import "TPCPreferencesImportExport.h"
#import "TPCPreferencesLocalPrivate.h"
#import "TPCPreferencesReload.h"
#import "TPCPreferencesUserDefaults.h"
#import "TXMasterControllerPrivate.h"
#import "TXWindowControllerPrivate.h"
#import "TXMenuControllerInternal.h"

#if TEXTUAL_BUILT_WITH_SPARKLE_ENABLED == 1
#import <Sparkle/Sparkle.h>
#endif

NS_ASSUME_NONNULL_BEGIN

@implementation TXMenuController

- (void)prepareInitialState
{
	if ([TPCPreferences soundIsMuted]) {
		self.muteNotificationsSoundsDockMenuItem.state = NSControlStateValueOn;
		self.muteNotificationsSoundsFileMenuItem.state = NSControlStateValueOn;
	}

	[self.channelViewGeneralMenu itemWithTag:MTWKGeneralChannelMenu].submenu = [self.mainMenuChannelMenu copy];

	[self nameMenuItemsAfterApplication];

	[self addHiddenShortcuts];

	[self findSharedShortcuts];

	[self setupOtherServices];

	[RZNotificationCenter() addObserver:self selector:@selector(menuItemWillPerformedAction:) name:NSMenuWillSendActionNotification object:nil];
	[RZNotificationCenter() addObserver:self selector:@selector(menuItemPerformedAction:) name:NSMenuDidSendActionNotification object:nil];

	[RZNotificationCenter() addObserver:self selector:@selector(mainWindowSelectionChanged:) name:TVCMainWindowSelectionChangedNotification object:nil];
}

/* The interface file says "Textual": Textual Dev says its own name (the
 bundle's; the product name is "Textual" in both) */
- (NSString *)applicationNameForMenus
{
	NSString *applicationName = [RZMainBundle() objectForInfoDictionaryKey:@"CFBundleName"];

	if (applicationName.length == 0) {
		applicationName = [TPCApplicationInfo applicationName];
	}

	return applicationName;
}

- (void)nameMenuItemsAfterApplication
{
	NSString *applicationName = [self applicationNameForMenus];

	NSDictionary<NSNumber *, NSString *> *titles = @{
		@(MTMMAppAboutApp) : TXTLS(@"BasicLanguage[app-n1]", applicationName),
		@(MTMMAppHideApp) : TXTLS(@"BasicLanguage[app-n2]", applicationName),
		@(MTMMAppQuitApp) : TXTLS(@"BasicLanguage[app-n3]", applicationName),
		@(MTMMHelpTextualHelp) : TXTLS(@"BasicLanguage[app-n4]", applicationName)
	};

	for (NSMenuItem *menuItem in NSApp.mainMenu.itemArray) {
		for (NSMenuItem *submenuItem in menuItem.submenu.itemArray) {
			NSString *title = titles[@(submenuItem.tag)];

			if (title) {
				submenuItem.title = title;
			}
		}
	}
}

/* A second shortcut for an item, unseen: the menu shows the item's own
 (Textual 7's, where the menus changed) */
- (void)addHiddenShortcuts
{
	/* Mentions shows ⌃5 with the other windows; ⇧⌘M from Textual 7 still works */
	NSMenu *windowMenu = self.mainMenuWindowMenuItem.submenu;

	NSMenuItem *mentionsItem = [windowMenu itemWithTag:MTMMWindowHighlightList];

	if (mentionsItem == nil) {
		return;
	}

	NSMenuItem *shortcutItem = [mentionsItem copy];

	shortcutItem.keyEquivalent = @"m";
	shortcutItem.keyEquivalentModifierMask = (NSEventModifierFlagCommand | NSEventModifierFlagShift);

	shortcutItem.hidden = YES;
	shortcutItem.allowsKeyEquivalentWhenHidden = YES;

	[windowMenu insertItem:shortcutItem atIndex:([windowMenu indexOfItem:mentionsItem] + 1)];

	/* View: the server list's ⌥⌘S (now ⌃⌘S) and the appearance's ⇧⌘D (now a submenu) */
	NSMenu *viewMenu = [NSApp.mainMenu itemWithTag:MTMainMenuView].submenu;

	NSMenuItem *serverListItem = [viewMenu itemWithTag:MTMMWindowToggleVisibilityOfServerList];

	if (serverListItem) {
		NSMenuItem *serverListShortcut = [serverListItem copy];

		serverListShortcut.keyEquivalent = @"s";
		serverListShortcut.keyEquivalentModifierMask = (NSEventModifierFlagCommand | NSEventModifierFlagOption);

		serverListShortcut.hidden = YES;
		serverListShortcut.allowsKeyEquivalentWhenHidden = YES;

		[viewMenu insertItem:serverListShortcut atIndex:([viewMenu indexOfItem:serverListItem] + 1)];
	}

	NSMenuItem *appearanceItem = [viewMenu itemWithTag:MTMMWindowToggleWindowAppearance];

	if (appearanceItem) {
		NSMenuItem *appearanceShortcut = [NSMenuItem menuItemWithTitle:appearanceItem.title target:self action:@selector(toggleMainWindowAppearance:) keyEquivalent:@"d" keyEquivalentMask:(NSEventModifierFlagCommand | NSEventModifierFlagShift)];

		appearanceShortcut.tag = MTMMWindowToggleWindowAppearance;

		appearanceShortcut.hidden = YES;
		appearanceShortcut.allowsKeyEquivalentWhenHidden = YES;

		[viewMenu insertItem:appearanceShortcut atIndex:([viewMenu indexOfItem:appearanceItem] + 1)];
	}

	/* View: ⌘+ for Increase Font Size, as ⌘= is ⇧⌘0 on keyboards like the German one */
	NSMenuItem *increaseFontItem = [viewMenu itemWithTag:MTMMViewIncreaseFontSize];

	if (increaseFontItem) {
		NSMenuItem *increaseFontShortcut = [increaseFontItem copy];

		increaseFontShortcut.keyEquivalent = @"+";
		increaseFontShortcut.keyEquivalentModifierMask = NSEventModifierFlagCommand;

		increaseFontShortcut.hidden = YES;
		increaseFontShortcut.allowsKeyEquivalentWhenHidden = YES;

		[viewMenu insertItem:increaseFontShortcut atIndex:([viewMenu indexOfItem:increaseFontItem] + 1)];
	}

	/* Go › Channels: Previous Unread Channel is ⌃⇧⌘⇥, the pair of Next's ⌃⌘⇥;
	 Textual 7's ⌃⇧⇥ (decided 2026-11-18) */
	NSMenu *navigateMenu = [NSApp.mainMenu itemWithTag:MTMainMenuNavigate].submenu;

	NSMenu *channelsMenu = [navigateMenu itemWithTag:MTMMNavigationChannelsMenu].submenu;

	NSMenuItem *previousUnreadItem = [channelsMenu itemWithTag:MTMMNavigationChannelsMenuPreviousUnreadChannel];

	if (previousUnreadItem) {
		NSMenuItem *previousUnreadShortcut = [previousUnreadItem copy];

		previousUnreadShortcut.keyEquivalentModifierMask = (NSEventModifierFlagControl | NSEventModifierFlagShift);

		previousUnreadShortcut.hidden = YES;
		previousUnreadShortcut.allowsKeyEquivalentWhenHidden = YES;

		[channelsMenu insertItem:previousUnreadShortcut atIndex:([channelsMenu indexOfItem:previousUnreadItem] + 1)];
	}
}

/* Delete Channel and Close Query share ⇧⌘⌫, the two Show Logs in Finder ⇧⌘L.
 Both menus are always in the menu bar, and the first item with a shortcut
 takes it, dimmed or not: only the menu that applies keeps them. */
- (void)findSharedShortcuts
{
	NSMutableArray<NSArray<NSMenuItem *> *> *pairs = [NSMutableArray array];

	for (NSMenuItem *channelItem in self.mainMenuChannelMenu.itemArray) {
		if (channelItem.keyEquivalent.length == 0) {
			continue;
		}

		for (NSMenuItem *queryItem in self.mainMenuQueryMenu.itemArray) {
			if ([queryItem.keyEquivalent isEqualToString:channelItem.keyEquivalent] &&
				queryItem.keyEquivalentModifierMask == channelItem.keyEquivalentModifierMask)
			{
				/* The shortcut, then the two items */
				NSMenuItem *shortcut = [NSMenuItem new];

				shortcut.keyEquivalent = channelItem.keyEquivalent;
				shortcut.keyEquivalentModifierMask = channelItem.keyEquivalentModifierMask;

				[pairs addObject:@[shortcut, channelItem, queryItem]];
			}
		}
	}

	self.sharedShortcutItems = pairs;

	[self updateSharedShortcuts];
}

- (void)updateSharedShortcuts
{
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	BOOL queryApplies = (c.isPrivateMessage || c.isUtility);

	for (NSArray<NSMenuItem *> *pair in self.sharedShortcutItems) {
		NSMenuItem *shortcut = pair[0];

		NSMenuItem *keeps = ((queryApplies) ? pair[2] : pair[1]);
		NSMenuItem *gives = ((queryApplies) ? pair[1] : pair[2]);

		gives.keyEquivalent = @"";

		keeps.keyEquivalent = shortcut.keyEquivalent;
		keeps.keyEquivalentModifierMask = shortcut.keyEquivalentModifierMask;
	}
}

- (void)setupOtherServices
{
	[self.fileTransferController startUsingDownloadDestinationURL];
}

- (void)prepareForApplicationTermination
{
	LogToConsoleTerminationProgress("Preparing menu controller");

	[self.fileTransferController prepareForApplicationTermination];
}

- (void)preferencesChanged
{
	[self.fileTransferController clearIPAddress];
}

- (void)mainWindowSelectionChanged:(NSNotification *)notification
{
	if (self.menuIsOpen == NO) {
		[self resetSelectedItems];
	}

	[self updateSharedShortcuts];

	/* When the selection changes, menus that may be dynamic are force
	 revalidated so that Command I (or other shortcuts) work with channel
	 selected, but not for the server console. */
	NSMenuItem *channelMenu = self.mainMenuChannelMenuItem;

	[self _forceMenuItemValidation:channelMenu];

	NSMenuItem *queryMenu = self.mainMenuQueryMenuItem;

	[self _forceMenuItemValidation:queryMenu];
}

- (void)_forceMenuItemValidation:(NSMenuItem *)menuItem
{
	NSParameterAssert(menuItem != nil);

	id target = menuItem.target;

	if (target == nil) {
		return;
	}

	if ([target respondsToSelector:@selector(validateMenuItem:)]) {
		[target performSelector:@selector(validateMenuItem:) withObject:menuItem];
	}
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
	NSParameterAssert(menuItem != nil);

	if (masterController().applicationIsTerminating) {
		return NO;
	}

	/* Menu validation works in two passes:
		 1. First -_validateMenuItem: is called which performs validation for
		    the individual menu item including hiding it and related items.
		 2. The result is then passed to the logic below which performs more
		    specialized work such as disabling large group of menu items when
		    the trial has expired.
	 */
	BOOL validationResult = [self _validateMenuItem:menuItem];

	/* A hidden second shortcut (-addHiddenShortcuts) shares its item's tag */
	if (menuItem.allowsKeyEquivalentWhenHidden) {
		menuItem.hidden = YES;
	}

	if (validationResult == NO) {
		return NO;
	}

	NSUInteger tag = menuItem.tag;

	/* The submenus of the main menu are all targets of the menu
	 controller so that we can chose to hide or show some depending
	 on context. For the top most submenus, we have nothing further
	 to do after performing initial validation. */
	switch (tag) {
		case MTMainMenuApp:
		case MTMainMenuFile:
		case MTMainMenuEdit:
		case MTMainMenuView:
		case MTMainMenuServer:
		case MTMainMenuChannel:
		case MTMainMenuQuery:
		case MTMainMenuNavigate:
		case MTMainMenuWindow:
		case MTMainMenuHelp:
		{
			return YES;
		}
	} // switch

	/* When the main window is not the focused window or when we are
	 in a sheet, most items can be disabled which means at this point
	 we will default to disabled and allow the bottom logic to enable
	 only the bare essentials. */
	TVCMainWindow *currentWindow = TVCMainWindow.currentWindow;

	BOOL defaultToNoForSheet = ( currentWindow.attachedSheet != nil ||
								(currentWindow.mainWindow == NO &&
								 currentWindow.isBeneathMouse == NO));

	if (defaultToNoForSheet) {
		validationResult = NO;
	}

	/* If the app has not finished launching,
	 then default everything to disabled. */
	if (masterController().applicationIsLaunched == NO) {
		validationResult = NO;
	}

	/* If trial is expired, then default everything to disabled. */
	BOOL isTrialExpired = NO;

#if TEXTUAL_BUILT_WITH_LICENSE_MANAGER == 1
	if (TLOLicenseManagerTextualIsRegistered() == NO && TLOLicenseManagerIsTrialExpired()) {
		/* Set flag letting logic know trial expired */
		isTrialExpired = YES;

		/* Disable everything by default except "Manage license…" and the
		 import, which brings a Textual 7 licence along */
		validationResult = (tag == MTMMAppManageLicense || tag == MTMMFileImportFromEarlierVersion);
	} // if
#endif

	/* If certain items are hidden because of sheet but not because
	 of the trial being expired, then enable additional items. */
	if (validationResult == NO && defaultToNoForSheet && isTrialExpired == NO) {
		switch (tag) {
			case MTMMAppAboutApp: // "About Textual"
			case MTMMAppPreferences: // "Preferences…"
			case MTMMAppManageLicense: // "Manage License…"
			case MTMMAppCheckForUpdates: // "Check for Updates…"
			case MTMMHelpAdvancedMenuEnableDeveloperMode: // "Enable Developer Mode"
			case MTMMHelpAdvancedMenuHiddenPreferences: // "Hidden Preferences…"
			case MTMMFileDisableAllNotifications: // "Mute Notifications"
			case MTMMFileDisableAllNotificationSounds: // "Mute Sounds"
			case MTDockMenuDisableAllNotifications: // "Mute Notifications"
			case MTDockMenuDisableAllNotificationSounds: // "Mute Sounds"
			{
				validationResult = YES;

				break;
			}
		} // switch
	} // if

	/* These are the bare minimum of menu items that must be enabled
	 at all times because they are essential to the entire application. */
	/* This list may look incomplete but it isn't. Many menu items,
	 such as Undo, Cut, Copy, Quit, etc. are not a target of the menu
	 controller which means they never pass through this logic. */
	if (validationResult == NO) {
		switch (tag) {
			case MTMMAppAboutApp: // "About Textual"
			case MTMMAppQuitApp: // "Quit Textual"
			case MTMMFilePrint: // "Print"
			case MTMMFileCloseWindow: // "Close Window"
			case MTMMEditPaste: // "Paste"
			case MTMMViewToggleFullscreen: // "Enter Full Screen"
			case MTMMWindowMainWindow: // "Main Window"
			case MTMMHelpTextualHelp: // "Textual Help"
			case MTMMHelpKeyboardShortcuts: // "Keyboard Shortcuts"
			case MTMMHelpWhatsNew: // "What's New in Textual 8"
			case MTMMHelpSetupAssistant: // "Setup Assistant…"
			case MTMMHelpReportBug: // "Report a Bug…"
			case MTMMHelpIdeasAndQuestions: // "Ideas & Questions"
			case MTMMHelpContactSupport: // "Contact Support"
			case MTMMHelpPrivacyPolicy: // "Privacy Policy"
			case MTMMHelpLicenseAgreement: // "Terms"
			case MTMMHelpAcknowledgements: // "Acknowledgements"
			case MTMMHelpAdvancedMenu: // "Advanced"
			case MTMMHelpAdvancedMenuExportPreferences: // "Export Preferences"
			{
				validationResult = YES;

				break;
			}
		} // switch
	} // if

	return validationResult;
}

/* Each menu has its own validator. An item's tag starts with its menu's number
 (Server items are 5xx) and a submenu's items carry their parent's tag × 10000
 (Channel → Modes is 609, its items 6090000…). */
- (BOOL)_validateMenuItem:(NSMenuItem *)menuItem
{
	NSParameterAssert(menuItem != nil);

	NSInteger tag = menuItem.tag;

	/* Channel and Query stay in the menu bar: their items are dimmed unless
	 a channel, or a private message, is selected */
	NSMenu *itemMenu = menuItem.menu;

	while (itemMenu.supermenu && itemMenu != self.mainMenuChannelMenu && itemMenu != self.mainMenuQueryMenu) {
		itemMenu = itemMenu.supermenu;
	}

	if (itemMenu == self.mainMenuChannelMenu || itemMenu == self.mainMenuQueryMenu) {
		IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

		BOOL applies = ((itemMenu == self.mainMenuChannelMenu) ? c.isChannel : (c.isPrivateMessage || c.isUtility));

		if (applies == NO) {
			menuItem.state = NSControlStateValueOff;

			return NO;
		}
	}

	/* Mute: checked while muted */
	if (menuItem.action == @selector(toggleMute:)) {
		IRCTreeItem *item = [self _treeItemToMuteForMenuItem:menuItem];

		menuItem.state = ((item) ? [item.associatedClient isTreeItemMuted:item] : NSControlStateValueOff);

		return (item != nil);
	}

	/* Pop-out windows: not from the pop-out itself */
	if (menuItem.action == @selector(openInNewWindow:)) {
		IRCTreeItem *item = [self _treeItemToPopOutForMenuItem:menuItem];

		return (item && [TVCMainWindow popOutWindowForItem:item] != TVCMainWindow.currentWindow);
	}

	if (tag < 100) {
		return [self _validateMainMenuItem:menuItem];
	}

	if (tag >= 10000) {
		tag /= 10000;
	}

	/* Moved to another menu, an item keeps its tag (plugins look items up
	 by it), so its first menu's validator still handles it: View has items
	 from Window (8xx) and Go (7xx), File and the app menu from Help (9xx)
	 and File (2xx). */

	switch (tag / 100) {
		case 1: // App
		{
			return [self _validateAppMenuItem:menuItem];
		}
		case 2: // File
		{
			return [self _validateFileMenuItem:menuItem];
		}
		case 3: // Edit
		{
			return [self _validateEditMenuItem:menuItem];
		}
		case 4: // View
		{
			return [self _validateViewMenuItem:menuItem];
		}
		case 5: // Server
		{
			return [self _validateServerMenuItem:menuItem];
		}
		case 6: // Channel
		{
			return [self _validateChannelMenuItem:menuItem];
		}
		case 18: // Query
		{
			return [self _validateQueryMenuItem:menuItem];
		}
		case 7: // Navigation
		{
			return [self _validateNavigationMenuItem:menuItem];
		}
		case 8: // Window
		{
			return [self _validateWindowMenuItem:menuItem];
		}
		case 9: // Help
		{
			return [self _validateHelpMenuItem:menuItem];
		}
		case 16: // UserControls
		{
			return [self _validateUserControlsMenuItem:menuItem];
		}
		case 10: // WebView: channel names
		case 11: // WebView: links
		case 12: // WebView: everything else
		{
			return [self _validateWebViewMenuItem:menuItem];
		}
		default:
		{
			break;
		}
	}

	return YES;
}

/* The main menu's own items (its submenus) */
- (BOOL)_validateMainMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMainMenuChannel: // "Channel"
		{
			[self showMainMenuItem:menuItem withSubmenu:self.mainMenuChannelMenu];

			return YES;
		}

		case MTMainMenuQuery: // "Private Message"
		{
			[self showMainMenuItem:menuItem withSubmenu:self.mainMenuQueryMenu];

			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* A hidden item has no submenu, so its shortcuts don't work. The submenu goes
 in before the item shows: the menu bar draws the submenu's title, and showing
 the item first left an empty gap there until it was clicked. */
- (void)showMainMenuItem:(NSMenuItem *)menuItem withSubmenu:(nullable NSMenu *)submenu
{
	NSParameterAssert(menuItem != nil);

	/* Channel and Query are always in the menu bar (their items dimmed when
	 they don't apply): shown and hidden with the selection, the menu bar
	 now and then drew an empty slot for them until a menu was opened. */
	if (submenu && menuItem.submenu != submenu) {
		menuItem.submenu = submenu;
	}

	menuItem.hidden = (submenu == nil);
}

/* App */
- (BOOL)_validateAppMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMMAppManageLicense: // "Manage License…"
		{
#if TEXTUAL_BUILT_WITH_LICENSE_MANAGER == 0
			menuItem.hidden = YES;
#endif

			return YES;
		}

		case MTMMAppCheckForUpdates: // "Check for Updates…"
		{
#if TEXTUAL_BUILT_WITH_SPARKLE_ENABLED == 0
			menuItem.hidden = YES;
#endif

			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* File */
- (BOOL)_validateFileMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		case MTMMFileRemoveEarlierVersionData: // "Remove Textual 7 Data…"
		{
			/* Only after everything of it came over */
			BOOL removable = (TPCLegacyImport.sourceImportedCompletely != nil);

			menuItem.hidden = (removable == NO);

			return removable;
		}
		case MTMMFileCloseWindow: // "Close Window"
		{
			TXCommandWKeyAction keyAction = [TPCPreferences commandWKeyAction];

			if (keyAction == TXCommandWKeyActionCloseWindow || TVCMainWindow.focusedWindow == nil) {
				menuItem.title = TXTLS(@"BasicLanguage[1f6-bg]");

				return YES;
			}

			if (u == nil) {
				return NO;
			}

			switch (keyAction) {
				case TXCommandWKeyActionPartChannel:
				{
					if (c == nil) {
						menuItem.title = TXTLS(@"BasicLanguage[1f6-bg]");

						return NO;
					}

					if (c.isChannel) {
						menuItem.title = TXTLS(@"BasicLanguage[5td-3f]");

						if (c.isActive == NO) {
							return NO;
						}
					} else if (c.isPrivateMessage) {
						menuItem.title = TXTLS(@"BasicLanguage[hri-l0]");
					} else if (c.isUtility) {
						menuItem.title = TXTLS(@"BasicLanguage[1f6-bg]");
					}

					break;
				}
				case TXCommandWKeyActionDisconnect:
				{
					menuItem.title = TXTLS(@"BasicLanguage[w3a-je]", u.networkNameAlt);

					if (u.isConnecting == NO && u.isConnected == NO) {
						return NO;
					}

					break;
				}
				case TXCommandWKeyActionTerminate:
				{
					menuItem.title = TXTLS(@"BasicLanguage[x97-ro]", [self applicationNameForMenus]);

					break;
				}
				default:
				{
					break;
				}
			}

			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Edit */
- (BOOL)_validateEditMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMMEditPaste: // "Paste"
		{
			/* An editable picture well (the server icon in Server Properties) takes a picture */
			id keyFirstResponder = [NSApp keyWindow].firstResponder;

			if (TVCMainWindow.focusedWindow == nil && [keyFirstResponder isKindOfClass:[NSImageView class]]) {
				return ([keyFirstResponder isEditable] && [NSImage canInitWithPasteboard:RZPasteboard()]);
			}

			/* Something to paste, by the kinds offered, without reading it:
			 menus are checked often, whenever a shortcut is looked up */
			if ([self pasteboardHasPasteableContent] == NO) {
				return NO;
			}

			if ((TVCMainWindow.focusedWindow != nil)) {
				return TVCMainWindow.currentWindow.inputTextField.editable;
			}

			if ([keyFirstResponder respondsToSelector:@selector(isEditable)]) {
				return [keyFirstResponder isEditable];
			}

			return NO;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Text anywhere; files (the dropped files sheet) and a picture (uploaded where
 the network offers it) in the main window */
- (BOOL)pasteboardHasPasteableContent
{
	NSPasteboard *pasteboard = RZPasteboard();

	if ([pasteboard availableTypeFromArray:@[NSPasteboardTypeString]] != nil) {
		return YES;
	}

	if (TVCMainWindow.focusedWindow == nil) {
		return NO;
	}

	return ([pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL]] != nil || [NSImage canInitWithPasteboard:pasteboard]);
}

/* View */
- (BOOL)_validateViewMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMMViewMarkScrollback: // "Add Marker"
		case MTMMViewScrollbackMarker: // "Go to Marker"
		case MTMMViewMarkAllAsRead: // "Mark All as Read"
		case MTMMViewClearScrollback: // "Clear Messages"
		case MTMMViewIncreaseFontSize: // "Increase Font Size"
		case MTMMViewDecreaseFontSize: // "Decrease Font Size"
		{
			return (self.selectedViewController != nil);
		}

		case MTMMViewToggleFullscreen:
		{
			NSWindow *keyWindow = NSApp.keyWindow;

			BOOL inFullScreen = ((keyWindow.styleMask & NSWindowStyleMaskFullScreen) == NSWindowStyleMaskFullScreen);

			menuItem.title = TXTLS((inFullScreen) ? @"BasicLanguage[app-f2]" : @"BasicLanguage[app-f1]");

			NSWindowCollectionBehavior collectionBehavior = keyWindow.collectionBehavior;

			return ((collectionBehavior & NSWindowCollectionBehaviorFullScreenAuxiliary) == NSWindowCollectionBehaviorFullScreenAuxiliary ||
					(collectionBehavior & NSWindowCollectionBehaviorFullScreenPrimary) == NSWindowCollectionBehaviorFullScreenPrimary);
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Server */
- (BOOL)_validateServerMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;

	switch (tag) {
		case MTMMServerConnect: // "Connect"
		{
			if (u == nil) {
				menuItem.hidden = NO;
				
				return NO;
			}

			BOOL connected = (u.isConnected || u.isConnecting);
			
			menuItem.hidden = connected;

			return (connected == NO && u.isQuitting == NO);
		}

		case MTMMServerConnectWithoutProxy: // "Connect Without Proxy"
		{
			/* Shift alone; Caps Lock and the function key don't count */
			NSEventModifierFlags flags = ([NSEvent modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand));

			if (flags != NSEventModifierFlagShift) {
				menuItem.hidden = YES;

				return NO;
			}

			if (u == nil) {
				menuItem.hidden = YES;

				return NO;
			}

			BOOL condition = (u.isConnected || u.isConnecting ||
					u.config.proxyType == IRCConnectionProxyTypeNone);

			menuItem.hidden = condition;

			return (condition == NO && u.isQuitting == NO);
		}

		case MTMMServerDisconnect: // "Disconnect"
		{
			BOOL connected = (u.isConnected || u.isConnecting);
			
			menuItem.hidden = (connected == NO);
			
			return connected;
		}

		case MTMMServerCancelReconnect: // "Cancel Reconnect"
		{
			BOOL reconnecting = u.isReconnecting;
			
			menuItem.hidden = (reconnecting == NO);
			
			return reconnecting;
		}

		case MTMMServerChannelList: // "Browse Channels…"
		{
			return u.isLoggedIn;
		}

		case MTMMServerChangeNickname: // "Change Nickname…"
		{
			return u.isConnected;
		}

		case MTMMServerEditBouncer: // "Edit Bouncer…", shown for a server going through one
		{
			BOOL linked = (u.bouncerAccount != nil);

			menuItem.hidden = (linked == NO);

			return linked;
		}

		case MTMMServerCheckForNewNetworks: // "Check for New Networks", shown for a server going through a bouncer
		{
			IRCBouncerAccount *account = u.bouncerAccount;

			menuItem.hidden = (account == nil);

			return (account && [worldController() clientCheckingNetworksOfBouncerAccount:account] != nil);
		}

		case MTMMServerDuplicateServer: // "Duplicate Server"
		case MTMMServerAddChannel: // "Add Channel…"
		case MTMMServerServerProperties: // "Server Properties…"
		{
			return (u != nil);
		}

		case MTMMServerDeleteServer: // "Delete Server…"
		{
			return (u && u.isConnecting == NO && u.isConnected == NO);
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Channel */
- (BOOL)_validateChannelMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		/* With several selected, every one it applies to, counted in the title */
		case MTMMChannelJoinChannel: // "Join Channel"
		{
			NSUInteger count = self.channelsToJoin.count;

			menuItem.title = ((count > 1) ? TXTLS(@"BasicLanguage[jn2-ch]", count) : TXTLS(@"BasicLanguage[jn1-ch]"));

			menuItem.hidden = (count == 0);

			return YES;
		}

		case MTMMChannelLeaveChannel: // "Leave Channel"
		{
			NSUInteger count = self.channelsToLeave.count;

			menuItem.title = ((count > 1) ? TXTLS(@"BasicLanguage[lv2-ch]", count) : TXTLS(@"BasicLanguage[5td-3f]"));

			menuItem.hidden = (count == 0);

			NSMenuItem *joinChannel = [menuItem.menu itemWithTag:MTMMChannelJoinChannel];

			[menuItem.menu itemWithTag:MTMMChannelLeaveChannelSeparator].hidden = (menuItem.hidden && joinChannel.hidden);

			return YES;
		}

		case MTMMChannelAddChannel: // "Add Channel…"
		{
			return (u != nil);
		}

		case MTMMChannelDeleteChannel: // "Delete Channel…"
		{
			NSUInteger count = self.channelsToDelete.count;

			menuItem.title = ((count > 1) ? TXTLS(@"BasicLanguage[dl2-ch]", count) : TXTLS(@"BasicLanguage[dl1-ch]"));

			return YES;
		}

		case MTMMChannelViewLogs: // "Show Logs in Finder"
		{
			return [TPCPreferences logToDiskIsEnabled];
		}

		case MTMMChannelModifyTopic: // "Edit Topic…"
		case MTMMChannelModesMenu: // "Modes"
		case MTMMChannelListOfBans: // "Bans…"
		{
			return (u.isLoggedIn && c.isActive);
		}

		case MTMMChannelListOfBanExceptions: // "Ban Exceptions…"
		{
			menuItem.hidden = ([u.supportInfo isListSupported:IRCISupportInfoListTypeBanException] == NO);

			return (u.isLoggedIn && c.isActive);
		}

		case MTMMChannelListOfInviteExceptions: // "Invite Exceptions…"
		{
			menuItem.hidden = ([u.supportInfo isListSupported:IRCISupportInfoListTypeInviteException] == NO);

			return (u.isLoggedIn && c.isActive);
		}

		case MTMMChannelCopyUniqueIdentifier: // "Copy Unique Identifier"
		{
			/* For scripts and support: with Developer Mode on */
			menuItem.hidden = ([TPCPreferences developerModeEnabled] == NO);

			[menuItem.menu itemWithTag:MTMMChannelChannelPropertiesSeparator].hidden = menuItem.hidden;

			return (c != nil);
		}
		case MTMMChannelListOfQuiets: // "Quiets…"
		{
			menuItem.hidden = ([u.supportInfo isListSupported:IRCISupportInfoListTypeQuiet] == NO);

			return (u.isLoggedIn && c.isActive);
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Query */
- (BOOL)_validateQueryMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		case MTMMQueryCloseQuery: // "Close Private Message"
		{
			NSUInteger count = self.privateMessagesToClose.count;

			menuItem.title = ((count > 1) ? TXTLS(@"BasicLanguage[cl2-pm]", count) : TXTLS(@"BasicLanguage[hri-l0]"));

			return YES;
		}

		case MTMMQueryProperties: // "Properties…"
		{
			/* The Query menu is used for utility windows too */
			menuItem.hidden = (c.isPrivateMessage == NO);

			return c.isPrivateMessage;
		}

		case MTMMQueryQueryLogs: // "Show Logs in Finder"
		{
			/* Query menu is used for utility windows too so we
			 hide "Show Logs in Finder" for anything except private messages. */
			BOOL isQuery = c.isPrivateMessage;

			menuItem.hidden = (isQuery == NO);

			[menuItem.menu itemWithTag:MTMMQueryCloseQuerySeparator].hidden = (isQuery == NO);

			return [TPCPreferences logToDiskIsEnabled];
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Navigation */
- (BOOL)_validateNavigationMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMMNavigationJumpToCurrentSession: // "Jump to Current Session"
		case MTMMNavigationJumpToPresent: // "Jump to Present"
		{
			return (self.selectedViewController != nil);
		}

		case MTMMNavigationNextHighlight: // "Next Highlight"
		case MTMMNavigationPreviousHighlight: // "Previous Highlight"
		{
			TVCLogController *viewController = self.selectedViewController;

			if (viewController == nil) {
				return NO;
			}

			return [viewController highlightAvailable:(tag == MTMMNavigationPreviousHighlight)];
		}

		/* They move the main window's selection: a pop-out has no server list */
		case MTMMNavigationServersMenuNextServer:
		case MTMMNavigationServersMenuPreviousServer:
		case MTMMNavigationServersMenuNextActiveServer:
		case MTMMNavigationServersMenuPreviousActiveServer:
		case MTMMNavigationChannelsMenuNextChannel:
		case MTMMNavigationChannelsMenuPreviousChannel:
		case MTMMNavigationChannelsMenuNextActiveChannel:
		case MTMMNavigationChannelsMenuPreviousActiveChannel:
		case MTMMNavigationChannelsMenuNextUnreadChannel:
		case MTMMNavigationChannelsMenuPreviousUnreadChannel:
		case MTMMNavigationChannelsMenuNextImportantChannel:
		case MTMMNavigationMoveBackward:
		case MTMMNavigationMoveForward:
		case MTMMNavigationPreviousSelection:
		{
			return (TVCMainWindow.currentWindow.isPopOut == NO);
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Window */
- (BOOL)_validateWindowMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		case MTMMWindowToggleVisibilityOfServerList: // "Show Server List" / "Hide Server List" (View menu)
		case MTMMWindowSortChannelList: // "Sort Channels by Name" (View menu)
		case MTMMWindowResetWindowToDefaultSize: // "Reset Window to Default Size"
		{
			BOOL isMainWindowMain = TVCMainWindow.currentWindow.mainWindow;

			if (tag == MTMMWindowToggleVisibilityOfServerList) {
				BOOL collapsed = TVCMainWindow.currentWindow.contentSplitView.serverListCollapsed;

				menuItem.title = TXTLS((collapsed) ? @"BasicLanguage[app-v1]" : @"BasicLanguage[app-v2]");
			}

			menuItem.hidden = (isMainWindowMain == NO);

			if (tag == MTMMWindowSortChannelList) {
				[menuItem.menu itemWithTag:MTMMWindowSortChannelListSeparator].hidden = (isMainWindowMain == NO);
			} else if (tag == MTMMWindowResetWindowToDefaultSize) {
				[menuItem.menu itemWithTag:MTMMWindowResetWindowToDefaultSizeSeparator].hidden = (isMainWindowMain == NO);
			}

			/* A pop-out has no server list */
			if (tag == MTMMWindowToggleVisibilityOfServerList || tag == MTMMWindowSortChannelList) {
				return (TVCMainWindow.currentWindow.isPopOut == NO);
			}

			return YES;
		}

		case MTMMWindowGroupServersByBouncer: // "Group Servers by Bouncer", shown once a server goes through a bouncer
		{
			TVCMainWindow *window = TVCMainWindow.currentWindow;

			menuItem.hidden = (window.mainWindow == NO || [mainWindow() serverListHasServersOfBouncers] == NO);

			menuItem.state = (([mainWindow() serverListGroupsServersByBouncer]) ? NSControlStateValueOn : NSControlStateValueOff);

			return (window.isPopOut == NO);
		}

		case MTMMWindowMainWindow: // "Main Window"
		{
			/* "Main Window" brings the main window back */
			menuItem.hidden = mainWindow().mainWindow;

			return YES;
		}

		case MTMMWindowToggleVisibilityOfMemberList: // "Show Member List" / "Hide Member List" (View menu)
		{
			BOOL isMainWindowMain = TVCMainWindow.currentWindow.mainWindow;

			menuItem.hidden = (isMainWindowMain == NO);

			BOOL collapsed = TVCMainWindow.currentWindow.contentSplitView.memberListCollapsed;

			menuItem.title = TXTLS((collapsed) ? @"BasicLanguage[app-v3]" : @"BasicLanguage[app-v4]");

			return c.isChannel;
		}

		case MTMMWindowToggleWindowAppearanceSystem: // "Appearance" › "System", "Light", "Dark"
		case MTMMWindowToggleWindowAppearanceLight:
		case MTMMWindowToggleWindowAppearanceDark:
		{
			TXPreferredAppearance appearance = (TXPreferredAppearance)(tag - MTMMWindowToggleWindowAppearanceSystem);

			menuItem.state = (([TPCPreferences appearance] == appearance) ? NSControlStateValueOn : NSControlStateValueOff);

			return YES;
		}

		case MTMMWindowToggleWindowAppearance: // "Appearance" (View menu)
		{
			BOOL isMainWindowMain = TVCMainWindow.currentWindow.mainWindow;

			menuItem.hidden = (isMainWindowMain == NO);

			[menuItem.menu itemWithTag:MTMMWindowToggleWindowAppearanceSeparator].hidden = (isMainWindowMain == NO);

			return YES;
		}

		case MTMMWindowAddressBook: // "Address Book"
		case MTMMWindowIgnoreList: // "Ignore List"
		{
			BOOL isMainWindowMain = TVCMainWindow.currentWindow.mainWindow;

			menuItem.hidden = (isMainWindowMain == NO);

			return (u != nil);
		}

		case MTMMWindowViewLogs: // "Show All Logs in Finder"
		{
			return [TPCPreferences logToDiskIsEnabled];
		}

		case MTMMWindowHighlightList: // "Mentions"
		{
			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* Help */
- (BOOL)_validateHelpMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	switch (tag) {
		case MTMMHelpAdvancedMenuEnableDeveloperMode: // Developer Mode
		{
			if ([TPCPreferences developerModeEnabled]) {
				menuItem.state = NSControlStateValueOn;
			} else {
				menuItem.state = NSControlStateValueOff;
			}

			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* The chat view's context menus */
- (BOOL)_validateWebViewMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		case MTWKGeneralPaste: // "Paste" (WebView)
		{
			/* Something to paste, by the kinds offered, without reading it:
			 menus are checked often, whenever a shortcut is looked up */
			if ([self pasteboardHasPasteableContent] == NO) {
				return NO;
			}

			if ((TVCMainWindow.focusedWindow != nil)) {
				return TVCMainWindow.currentWindow.inputTextField.editable;
			}

			id firstResponder = [NSApp keyWindow].firstResponder;

			if ([firstResponder respondsToSelector:@selector(isEditable)]) {
				return [firstResponder isEditable];
			}

			return NO;
		}

		case MTWKGeneralChangeNickname: // "Change Nickname…"
		{
			return u.isConnected;
		}

		case MTWKGeneralSearchWithGoogle: // "Search With Google"
		{
			TVCLogView *webView = self.selectedViewControllerBackingView;

			if (webView == nil) {
				return NO;
			}

			NSString *searchProviderName = [self searchProviderName];

			menuItem.title = TXTLS(@"BasicLanguage[1ll-h9]", searchProviderName);

			return webView.hasSelection;
		}

		case MTWKGeneralLookUpInDictionary: // "Look Up in Dictionary"
		{
			TVCLogView *webView = self.selectedViewControllerBackingView;

			if (webView == nil) {
				return NO;
			}

			NSString *selection = webView.selection;

			NSUInteger selectionLength = selection.length;

			if (selectionLength == 0 || selectionLength > 40) {
				menuItem.title = TXTLS(@"BasicLanguage[o5l-4s]");

				return NO;
			}

			if (selectionLength > 25) {
				selection = [selection substringToIndex:24];

				selection = [NSString stringWithFormat:@"%@…", selection.trim];
			}

			menuItem.title = TXTLS(@"BasicLanguage[zxs-yy]", selection);

			return (selectionLength > 0);
		}

		case MTWKGeneralCopy: // "Copy" (WebView)
		{
			TVCLogView *webView = self.selectedViewControllerBackingView;

			if (webView == nil) {
				return NO;
			}

			return webView.hasSelection;
		}

		case MTWKGeneralQueryLogs: // "Show Logs in Finder" (WebKit)
		{
			menuItem.hidden = (c.isPrivateMessage == NO);

			return [TPCPreferences logToDiskIsEnabled];
		}

		case MTWKGeneralChannelMenu: // "Channel" (WebKit)
		{
			menuItem.hidden = (c.isChannel == NO);

			/* "Show Logs in Finder" will appear above this menu item,
			 but if this is neither channel or query, then we
			 have to hide the separator above that so it's not
			 just sitting there with nothing beneath it. */
			NSMenuItem *queryLogs = [menuItem.menu itemWithTag:MTWKGeneralQueryLogs];

			[menuItem.menu itemWithTag:MTWKGeneralPasteSeparator].hidden = (menuItem.hidden && queryLogs.hidden);

			return YES;
		}

		default:
		{
			break;
		}
	}

	return YES;
}

/* The Give/Take items show what can be given or taken from the selected
 member, so they are shown and hidden as a group. This runs while "Add Ignore",
 the menu's first item, is validated: the items below it are validated later in
 the same pass and then see their new visibility. (Run for "All Modes Taken",
 the group's last item, the menu showed what was right the time before.) */
- (void)_updateUserControlsModeItems:(NSMenuItem *)menuItem
{
	NSParameterAssert(menuItem != nil);

	NSMenu *menu = menuItem.menu;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

#define _setHidden(tag, value)		[menu itemWithTag:(tag)].hidden = (value)

	if (c.isChannel == NO) {
		_setHidden(MTUserControlsGiveOwner, YES);
		_setHidden(MTUserControlsGiveOp, YES);
		_setHidden(MTUserControlsGiveHalfop, YES);
		_setHidden(MTUserControlsGiveVoice, YES);
		_setHidden(MTUserControlsTakeOwner, YES);
		_setHidden(MTUserControlsTakeOp, YES);
		_setHidden(MTUserControlsTakeHalfop, YES);
		_setHidden(MTUserControlsTakeVoice, YES);

		_setHidden(MTUserControlsAllModesGiven, YES);
		_setHidden(MTUserControlsAllModesGivenSeparator, YES);
		_setHidden(MTUserControlsAllModesTaken, YES);
		_setHidden(MTUserControlsAllModesTakenSeparator, YES);

		return;
	}

	_setHidden(MTUserControlsAllModesGivenSeparator, NO);
	_setHidden(MTUserControlsAllModesTakenSeparator, NO);

	/* Never offered when the server has no such prefix, however many are selected
	 (on networks where +q is a quiet, q is not a prefix) */
	BOOL halfOpModeSupported = [u.supportInfo modeSymbolIsUserPrefix:@"h"];
	BOOL ownerModeSupported = [u.supportInfo modeSymbolIsUserPrefix:@"q"];

	NSArray *nicknames = [self selectedMembers:menuItem];

	if (nicknames.count == 1)
	{
		IRCChannelUser *user = nicknames[0];

		IRCUserRank userRanks = user.ranks;

		BOOL UserHasModeQ = NO;
		BOOL UserHasModeO = ((userRanks & IRCUserRankNormalOperator) == IRCUserRankNormalOperator);
		BOOL UserHasModeH = NO;
		BOOL UserHasModeV = ((userRanks & IRCUserRankVoiced) == IRCUserRankVoiced);

		_setHidden(MTUserControlsGiveOp, UserHasModeO);
		_setHidden(MTUserControlsGiveVoice, UserHasModeV);
		_setHidden(MTUserControlsTakeOp, (UserHasModeO == NO));
		_setHidden(MTUserControlsTakeVoice, (UserHasModeV == NO));

		if (halfOpModeSupported == NO) {
			_setHidden(MTUserControlsGiveHalfop, YES);
			_setHidden(MTUserControlsTakeHalfop, YES);
		} else {
			UserHasModeH = ((userRanks & IRCUserRankHalfOperator) == IRCUserRankHalfOperator);

			_setHidden(MTUserControlsGiveHalfop, UserHasModeH);
			_setHidden(MTUserControlsTakeHalfop, (UserHasModeH == NO));
		}

		if (ownerModeSupported == NO) {
			_setHidden(MTUserControlsGiveOwner, YES);
			_setHidden(MTUserControlsTakeOwner, YES);
		} else {
			UserHasModeQ = ((userRanks & IRCUserRankChannelOwner) == IRCUserRankChannelOwner);

			_setHidden(MTUserControlsGiveOwner, UserHasModeQ);
			_setHidden(MTUserControlsTakeOwner, (UserHasModeQ == NO));
		}

		BOOL hideGiveSepItem = ((UserHasModeO == NO || UserHasModeV == NO) ||
								(UserHasModeH == NO && halfOpModeSupported) ||
								(UserHasModeQ == NO && ownerModeSupported));

		_setHidden(MTUserControlsAllModesGiven, hideGiveSepItem);

		BOOL hideTakenSepItem = (UserHasModeQ || UserHasModeO || UserHasModeH || UserHasModeV);

		_setHidden(MTUserControlsAllModesTaken, hideTakenSepItem);
	}
	else
	{
		_setHidden(MTUserControlsGiveOwner, (ownerModeSupported == NO));
		_setHidden(MTUserControlsGiveOp, NO);
		_setHidden(MTUserControlsGiveHalfop, (halfOpModeSupported == NO));
		_setHidden(MTUserControlsGiveVoice, NO);
		_setHidden(MTUserControlsTakeOwner, (ownerModeSupported == NO));
		_setHidden(MTUserControlsTakeOp, NO);
		_setHidden(MTUserControlsTakeHalfop, (halfOpModeSupported == NO));
		_setHidden(MTUserControlsTakeVoice, NO);

		_setHidden(MTUserControlsAllModesGiven, YES);
		_setHidden(MTUserControlsAllModesTaken, YES);
	}

#undef _setHidden
}

/* Whether your own status in the channel lets you use a member menu item
 (the usual server rules; the server still decides). An IRC operator may
 override channel rights, so for one everything stays available. */
- (BOOL)_ownStatusAllowsUserControlsItem:(NSUInteger)tag onClient:(IRCClient *)client inChannel:(IRCChannel *)channel
{
	if (client.userIsIRCop) {
		return YES;
	}

	IRCUserRank ranks = [channel findMember:client.userNickname].ranks;

	if (ranks & IRCUserRankIRCopByMode) {
		return YES;
	}

	BOOL isOwnerOrAdmin = ((ranks & (IRCUserRankChannelOwner | IRCUserRankSuperOperator)) != 0);
	BOOL isOperator = (isOwnerOrAdmin || (ranks & IRCUserRankNormalOperator) != 0);
	BOOL isHalfOperator = (isOperator || (ranks & IRCUserRankHalfOperator) != 0);

	switch (tag) {
		case MTUserControlsGiveOwner:
		case MTUserControlsTakeOwner:
		{
			return isOwnerOrAdmin;
		}
		case MTUserControlsGiveOp:
		case MTUserControlsTakeOp:
		case MTUserControlsGiveHalfop:
		case MTUserControlsTakeHalfop:
		{
			return isOperator;
		}
		default: // voice, ban, kick
		{
			return isHalfOperator;
		}
	}
}

- (BOOL)_selectionIsOnlyYourself:(NSMenuItem *)menuItem onClient:(IRCClient *)client
{
	NSArray<NSString *> *nicknames = [self selectedMembersNicknames:menuItem];

	if (nicknames.count == 0) {
		return NO;
	}

	for (NSString *nickname in nicknames) {
		if ([client nicknameIsMyself:nickname] == NO) {
			return NO;
		}
	}

	return YES;
}

/* The member menu (member list and nicknames in the chat view) */
- (BOOL)_validateUserControlsMenuItem:(NSMenuItem *)menuItem
{
	NSUInteger tag = menuItem.tag;

	IRCClient *u = TVCMainWindow.currentWindow.selectedClient;
	IRCChannel *c = TVCMainWindow.currentWindow.selectedChannel;

	switch (tag) {
		case MTUserControlsAddIgnore: // "Add Ignore"
		{
			[self _updateUserControlsModeItems:menuItem];

			/* To make it as efficient as possible, we only check for ignore
			 for the "Add Ignore" menu item. When that menu item is validated,
			 we validate "Modify Ignore" and "Remove Ignore" at the same time. */
			NSMenuItem *modifyIgnoreMenuItem = [menuItem.menu itemWithTag:MTUserControlsModifyIgnore];
			NSMenuItem *removeIgnoreMenuItem = [menuItem.menu itemWithTag:MTUserControlsRemoveIgnore];

			if (c.isUtility) {
				modifyIgnoreMenuItem.hidden = YES;

				removeIgnoreMenuItem.hidden = YES;

				menuItem.hidden = NO;

				return NO;
			}

			/* If less than or more than one user is selected, then hide all
			 menu items except "Add Ignore" and disable the "Add Ignore" item. */
			NSArray<IRCChannelUser *> *nicknames = [self selectedMembers:menuItem];

			NSString *hostmask = nicknames.firstObject.user.hostmask;

			if (nicknames.count != 1 || hostmask == nil) {
				modifyIgnoreMenuItem.hidden = YES;

				removeIgnoreMenuItem.hidden = YES;

				menuItem.hidden = NO;

				return NO;
			}

			/* Update visibility depending on whether ignore is available */
			/* When this logic was first introduced, we kept a reference to
			 the ignores in the represented object of the menu item.
			 This was stopped because information about the ignore can
			 change while the menu item is still open, making the object
			 we will reference when action is performed garbage. */
			NSArray *userIgnores = [u findIgnoresForHostmask:hostmask];

			BOOL condition = (userIgnores.count == 0);

			modifyIgnoreMenuItem.hidden = condition;

			removeIgnoreMenuItem.hidden = condition;

			menuItem.hidden = (condition == NO);

			return YES;
		}

		case MTUserControlsModifyIgnore: // "Modify Ignore"
		case MTUserControlsRemoveIgnore: // "Remove Ignore"
		{
			return YES;
		}

		case MTUserControlsIgnoreAccount: // "Ignore Account …"
		{
			/* Where the account is known and not ignored already */
			NSArray<NSString *> *nicknames = [self selectedMembersNicknames:menuItem];

			NSString *account = ((nicknames.count == 1) ? [u findUser:nicknames[0]].account : nil);

			BOOL ignored = NO;

			for (IRCAddressBookEntry *entry in u.config.ignoreList) {
				if ([entry checkAccountMatch:account]) {
					ignored = YES;

					break;
				}
			}

			menuItem.hidden = (c.isUtility || account.length == 0 || ignored);

			if (menuItem.hidden) {
				return NO;
			}

			menuItem.title = TXTLS(@"TVCMainWindow[nmi-ia]", account);

			return YES;
		}

		case MTUserControlsDontPreviewLinks: // "Don't Preview Links from …"
		{
			NSArray<NSString *> *nicknames = [self selectedMembersNicknames:menuItem];

			menuItem.hidden = (c.isUtility || nicknames.count != 1);

			if (menuItem.hidden) {
				return NO;
			}

			menuItem.title = TXTLS(@"TVCMainWindow[nmi-dp]", nicknames[0]);

			menuItem.state = [u ignoresInlineMediaFromNickname:nicknames[0]];

			return YES;
		}

		case MTUserControlsBanAccount: // "Ban Account …"
		{
			/* Where the server bans by account (ACCOUNTEXTBAN) and the account is known */
			NSArray<NSString *> *nicknames = [self selectedMembersNicknames:menuItem];

			NSString *account = nil;

			if (nicknames.count == 1) {
				account = [u findUser:nicknames[0]].account;
			}

			NSString *mask = ((account.length > 0) ? [u.supportInfo accountBanMaskForAccount:account] : nil);

			menuItem.hidden = (c.isChannel == NO || mask == nil);

			if (menuItem.hidden) {
				return NO;
			}

			menuItem.title = TXTLS(@"TVCMainWindow[bac-t1]", account);

			return (u.isLoggedIn && c.isActive && [self _ownStatusAllowsUserControlsItem:tag onClient:u inChannel:c]);
		}

		case MTUserControlsSearchMessages: // "Search Messages from …"
		{
			NSArray<NSString *> *nicknames = [self selectedMembersNicknames:menuItem];

			menuItem.hidden = (nicknames.count != 1);

			if (menuItem.hidden) {
				return NO;
			}

			menuItem.title = TXTLS(@"TVCMainWindow[srm-t1]", nicknames[0]);

			return YES;
		}

		case MTUserControlsQuiet: // "Quiet"
		{
			/* Where the server keeps a quiet list (not where q is the owner status) */
			menuItem.hidden = (c.isChannel == NO || [u.supportInfo isListSupported:IRCISupportInfoListTypeQuiet] == NO);

			if (menuItem.hidden) {
				return NO;
			}

			return (u.isLoggedIn && c.isActive && [self _ownStatusAllowsUserControlsItem:tag onClient:u inChannel:c]);
		}

		case MTUserControlsInviteTo: // "Invite To…"
		{
			/* From a channel you are in, as the action needs */
			if (u.isLoggedIn == NO || c.isChannel == NO || c.isActive == NO) {
				return NO;
			}

			NSUInteger channelCount = 0;

			for (IRCChannel *e in u.channelList) {
				if (c != e && e.isChannel) {
					channelCount++;
				}
			}

			return (channelCount > 0);
		}

		case MTUserControlsGetInfo: // "Get Info (Whois)"
		case MTUserControlsClientToClientMenu: // "Client-to-Client"
		{
			return (u.isLoggedIn && c.isUtility == NO);
		}

		case MTUserControlsPrivateMessage: // "Send Private Message"
		{
			menuItem.hidden = (c.isChannel == NO);

			return (u.isLoggedIn && c.isUtility == NO);
		}

		case MTUserControlsGiveOwner: // "Give Owner (+q)"
		case MTUserControlsGiveOp: // "Give Op (+o)"
		case MTUserControlsGiveHalfop: // "Give Halfop (+h)"
		case MTUserControlsGiveVoice: // "Give Voice (+v)"
		case MTUserControlsTakeOwner: // "Take Owner (-q)"
		case MTUserControlsTakeOp: // "Take Op (-o)"
		case MTUserControlsTakeHalfop: // "Take Halfop (-h)"
		case MTUserControlsTakeVoice: // "Take Voice (-v)"
		{
			if (u.isLoggedIn == NO || c.isActive == NO) {
				return NO;
			}

			/* Your own voice or half-op: most servers let you drop it yourself */
			if ((tag == MTUserControlsTakeVoice || tag == MTUserControlsTakeHalfop) && [self _selectionIsOnlyYourself:menuItem onClient:u]) {
				IRCUserRank ownRanks = [c findMember:u.userNickname].ranks;

				IRCUserRank rank = ((tag == MTUserControlsTakeVoice) ? IRCUserRankVoiced : IRCUserRankHalfOperator);

				if (ownRanks & rank) {
					return YES;
				}
			}

			return [self _ownStatusAllowsUserControlsItem:tag onClient:u inChannel:c];
		}

		case MTUserControlsAllModesGiven: // "All Modes Given"
		{
			return NO;
		}

		case MTUserControlsAllModesTaken: // "All Modes Taken"
		{
			return NO;
		}

		case MTUserControlsBan: // "Ban"
		case MTUserControlsKick: // "Kick"
		case MTUserControlsBanAndKick: // "Ban and Kick"
		{
			BOOL isChannel = c.isChannel;

			menuItem.hidden = (isChannel == NO);

			[menuItem.menu itemWithTag:MTUserControlsBanAndKickSeparator].hidden = (isChannel == NO);

			return (u.isLoggedIn && isChannel && c.isActive && [self _ownStatusAllowsUserControlsItem:tag onClient:u inChannel:c]);
		}

		case MTUserControlsIRCOperatorMenu: // "IRC Operator"
		{
			menuItem.hidden = (u.userIsIRCop == NO);

			return (u.isLoggedIn && c.isUtility == NO);
		}

		default:
		{
			break;
		}
	}

	return YES;
}

- (void)menuWillOpen:(NSMenu *)menu
{
	self.menuIsOpen = YES;

	self.pointedClient = TVCMainWindow.currentWindow.selectedClient;
	self.pointedChannel = TVCMainWindow.currentWindow.selectedChannel;

	self.menuPerformedActionLastOpen = NO;
}

- (void)menuDidClose:(NSMenu *)menu
{
	self.menuIsOpen = NO;

	/* This delegate callback is received before -menuItemPerformedAction:
	 is called. So that our selected items can be reset if the user did 
	 not perform an action, we call -menuClosedTimer the next time the 
	 main queue comes around. The action is performed on the current pass
	 which means this prevents a race. */
	XRPerformBlockAsynchronouslyOnMainQueue(^{
		[self _menuClosedTimer];
	});
}

- (void)_menuClosedTimer
{
	if (self.menuPerformedActionLastOpen) {
		return;
	}

	[self resetSelectedItems];
}

- (void)menuItemWillPerformedAction:(NSNotification *)aNote
{
	NSMenuItem *menuItem = aNote.userInfo[@"MenuItem"];

	if (menuItem.target != self) {
		return;
	}

	self.menuPerformedActionLastOpen = YES;
}

- (void)menuItemPerformedAction:(NSNotification *)aNote
{
	NSMenuItem *menuItem = aNote.userInfo[@"MenuItem"];

	if (menuItem.target != self) {
		return;
	}

	[self resetSelectedItems];
}

#pragma mark -
#pragma mark Selection

- (void)resetSelectedItems
{
	self.pointedClient = nil;
	self.pointedChannel = nil;
}

- (nullable IRCClient *)selectedClient
{
	IRCClient *pointedClient = self.pointedClient;

	if (pointedClient) {
		return pointedClient;
	}

	return TVCMainWindow.currentWindow.selectedClient;
}

- (nullable IRCChannel *)selectedChannel
{
	IRCChannel *pointedChannel = self.pointedChannel;

	if (pointedChannel) {
		return pointedChannel;
	}

	return TVCMainWindow.currentWindow.selectedChannel;
}

- (nullable TVCLogController *)selectedViewController
{
	IRCChannel *selectedChannel = self.selectedChannel;

	if (selectedChannel) {
		return selectedChannel.viewController;
	}

	return self.selectedClient.viewController;
}

- (nullable TVCLogView *)selectedViewControllerBackingView
{
	TVCLogController *viewController = self.selectedViewController;

	return viewController.backingView;
}

#pragma mark -
#pragma mark File Transfers

- (TDCFileTransferDialog *)fileTransferController
{
	return [TXSharedApplication sharedFileTransferDialog];
}

#pragma mark -
#pragma mark Other Actions

- (void)emptyAction:(nullable id)sender
{
	/* Empty action used to validate submenus */
}

@end

NS_ASSUME_NONNULL_END
