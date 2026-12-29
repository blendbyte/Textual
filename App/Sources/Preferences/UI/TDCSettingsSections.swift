/* *********************************************************************
*                  _____         _               _
*                 |_   _|____  _| |_ _   _  __ _| |
*                   | |/ _ \ \/ / __| | | |/ _` | |
*                   | |  __/>  <| |_| |_| | (_| | |
*                   |_|\___/_/\_\\__|\__,_|\__,_|_|
*
* Copyright (c) 2018 - 2020 Codeux Software, LLC & respective contributors.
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

import AppKit
import SwiftUI

/* The pages of the Settings window */

// MARK: - General

struct GeneralSettings: View
{
	@ObservedObject private var store = SettingsStore.shared

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .general)
			}

			if (TDCSettingsBridge.updatesAvailable) {
				Section {
					Picker(selection: store.value(get: { TDCSettingsBridge.updateMode }, set: { TDCSettingsBridge.updateMode = $0 })) {
						Text(SettingsText("set-gen-u0")).tag(0)
						Text(SettingsText("set-gen-u1")).tag(1)
						Text(SettingsText("set-gen-u2")).tag(2)
					} label: {
						SettingLabel(title: SettingsText("set-gen-u"), help: ((TDCSettingsBridge.updateMode == 2) ? nil : SettingsText("set-gen-uh")))
					}

					SettingToggle(title: SettingsText("set-gen-b"), help: SettingsText("set-gen-bh"),
								  isOn: store.bool("ReceiveBetaUpdates", then: { TDCSettingsBridge.betaUpdatesChanged() }))
				}
			}

			Section(SettingsText("set-gen-h1")) {
				SettingToggle(title: SettingsText("set-gen-q"), help: SettingsText("set-gen-qh"),
							  isOn: store.bool("ConfirmApplicationQuit"))

				SettingToggle(title: SettingsText("set-gen-a"), help: SettingsText("set-gen-ah"),
							  isOn: store.value(get: { TDCSettingsBridge.preventSleepWhileConnected }, set: { TDCSettingsBridge.preventSleepWhileConnected = $0 }))

				SettingToggle(title: SettingsText("set-gen-s"), help: SettingsText("set-gen-sh"),
							  isOn: store.bool("SetAwayOnScreenSleep"))

				Picker(selection: store.integer("AwayAfterInactivityMinutes")) {
					ForEach([0, 5, 10, 15, 30, 60], id: \.self) { minutes in
						Text(SettingsText("set-gen-i\(minutes)")).tag(minutes)
					}
				} label: {
					SettingLabel(title: SettingsText("set-gen-i"), help: SettingsText("set-gen-ih"))
				}

				LabeledContent {
					TextField(SettingsText("set-gen-am"), text: store.stringRemovedWhenEmpty("AwayMessage"), prompt: Text(SettingsText("set-gen-amp")))
						.labelsHidden()
						.frame(maxWidth: 220)
				} label: {
					SettingLabel(title: SettingsText("set-gen-am"), help: SettingsText("set-gen-amh"))
				}

				SettingToggle(title: SettingsText("set-gen-cb"), help: SettingsText("set-gen-cbh"),
							  isOn: store.bool("ComeBackWhenSendingMessage"))

				SettingToggle(title: SettingsText("set-gen-l"), help: SettingsText("set-gen-lh"),
							  isOn: store.bool("OpenClickedLinksInBackgroundBrowser"))
			}

			Section(SettingsText("set-gen-h2")) {
				Picker(selection: store.integer("Keyboard -> Command+W Key Action")) {
					Text(SettingsText("set-gen-w0")).tag(0)
					Text(SettingsText("set-gen-w1")).tag(1)
					Text(SettingsText("set-gen-w2")).tag(2)
					Text(SettingsText("set-gen-w3")).tag(3)
				} label: {
					SettingLabel(title: SettingsText("set-gen-w"))
				}

				SettingToggle(title: SettingsText("set-gen-c"), help: SettingsText("set-gen-ch"),
							  isOn: store.bool("CopyTextSelectionOnMouseUp"))
			}
		}
	}
}

// MARK: - Lists

struct ListsSettings: View
{
	@ObservedObject private var store = SettingsStore.shared

	/// Two preferences as one choice: nothing, the first, or both
	private func doubleClick(_ first: String, _ second: String) -> Binding<Int>
	{
		store.value(get: {
			let defaults = TPCPreferencesUserDefaults.shared()

			if (defaults.bool(forKey: second)) {
				return 2
			}

			return (defaults.bool(forKey: first) ? 1 : 0)
		}, set: { choice in
			let defaults = TPCPreferencesUserDefaults.shared()

			defaults.set((choice >= 1), forKey: first)
			defaults.set((choice == 2), forKey: second)
		})
	}

	private static let modeColors: [(String, String)] = [
		("set-lst-m1", "User List Mode Badge Colors -> +y"),
		("set-lst-m2", "User List Mode Badge Colors -> +q"),
		("set-lst-m3", "User List Mode Badge Colors -> +a"),
		("set-lst-m4", "User List Mode Badge Colors -> +o"),
		("set-lst-m5", "User List Mode Badge Colors -> +h"),
		("set-lst-m6", "User List Mode Badge Colors -> +v"),
		("set-lst-m7", "User List Mode Badge Colors -> no mode")
	]

	private static let unreadHighlightColor = "Server List Unread Message Count Badge Colors -> Highlight"

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .lists)
			}

			/* Both lists: their text, badges and rows */
			Section {
				LabeledContent {
					Picker("", selection: store.integer("Lists -> Text Size")) {
						Text(SettingsText("set-lst-z0")).tag(0)
						Text(SettingsText("set-lst-z1")).tag(1)
						Text(SettingsText("set-lst-z2")).tag(2)
					}
					.labelsHidden()
					.pickerStyle(.segmented)
					.fixedSize()
				} label: {
					SettingLabel(title: SettingsText("set-lst-z"), help: SettingsText("set-lst-zh"))
				}
			}

			Section(SettingsText("set-lst-h1")) {
				SettingToggle(title: SettingsText("set-lst-s"), help: SettingsText("set-lst-sh"),
							  isOn: store.value(get: { TDCSettingsBridge.keepChannelListSorted }, set: { TDCSettingsBridge.keepChannelListSorted = $0 }))

				Picker(SettingsText("set-lst-d1"), selection: doubleClick("ServerListDoubleClickConnectServer", "ServerListDoubleClickDisconnectServer")) {
					Text(SettingsText("set-lst-n")).tag(0)
					Text(SettingsText("set-lst-d1a")).tag(1)
					Text(SettingsText("set-lst-d1b")).tag(2)
				}

				Picker(SettingsText("set-lst-d2"), selection: doubleClick("ServerListDoubleClickJoinChannel", "ServerListDoubleClickLeaveChannel")) {
					Text(SettingsText("set-lst-n")).tag(0)
					Text(SettingsText("set-lst-d2a")).tag(1)
					Text(SettingsText("set-lst-d2b")).tag(2)
				}

				SettingToggle(title: SettingsText("set-lst-v"), help: SettingsText("set-lst-vh"),
							  isOn: store.bool("ChannelNavigationIsServerSpecific"))

				ColorPicker(selection: store.color(Self.unreadHighlightColor), supportsOpacity: false) {
					SettingLabel(title: SettingsText("set-lst-u"), help: SettingsText("set-lst-uh"))
				}
			}

			Section(SettingsText("set-lst-h2")) {
				Picker(SettingsText("set-lst-d3"), selection: store.integer("UserListDoubleClickAction")) {
					Text(SettingsText("set-lst-d3a")).tag(200)
					Text(SettingsText("set-lst-d3b")).tag(100)
					Text(SettingsText("set-lst-d3c")).tag(300)
				}

				SettingToggle(title: SettingsText("set-lst-t"), help: SettingsText("set-lst-th"),
							  isOn: store.bool("MemberListSortFavorsServerStaff"))
			}

			Section {
				ForEach(Self.modeColors, id: \.1) { (title, key) in
					ColorPicker(SettingsText(title), selection: store.color(key), supportsOpacity: false)
				}
			} header: {
				Text(SettingsText("set-lst-h3"))
			} footer: {
				HStack {
					Text(SettingsText("set-lst-mh"))
						.foregroundStyle(.secondary)

					Spacer()

					Button(SettingsText("set-reset")) {
						store.objectWillChange.send()

						TDCSettingsBridge.resetMemberListColors()

						TDCSettingsBridge.setColor(nil, forKey: Self.unreadHighlightColor)
					}
				}
			}
		}
	}
}

// MARK: - Servers

/* Nickname, Username, Real name: empty while typing, the default again once
 left empty (Return or leaving the field). Stored on every change, the empty
 field refilled with the default at once and the next letters went after it. */
private struct DefaultIdentityField: View
{
	let title: String
	let text: Binding<String> // removes the stored value when set to ""

	@State private var draft = ""
	@FocusState private var focused: Bool

	var body: some View
	{
		TextField(title, text: $draft, prompt: Text(SettingsText("set-optional")))
			.focused($focused)
			.onSubmit(commit)
			.onChange(of: focused) { _, isFocused in
				if (isFocused == false) {
					commit()
				}
			}
			.onChange(of: draft) { _, value in
				/* Not the default shown again: that stays unstored */
				if (value.trimmingCharacters(in: .whitespaces).isEmpty == false && value != text.wrappedValue) {
					text.wrappedValue = value
				}
			}
			.onAppear {
				draft = text.wrappedValue
			}
			.onDisappear(perform: commit)
	}

	private func commit()
	{
		guard draft.trimmingCharacters(in: .whitespaces).isEmpty else {
			return
		}

		text.wrappedValue = ""

		draft = text.wrappedValue
	}
}

struct ServersSettings: View
{
	@ObservedObject private var store = SettingsStore.shared

	private func seconds(_ value: Double) -> String
	{
		(value == 1) ? SettingsText("set-srv-s1") : SettingsText("set-srv-sn", value.formatted(.number.precision(.fractionLength(0...1))))
	}

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .servers)
			}

			Section {
				DefaultIdentityField(title: SettingsText("set-srv-i1"), text: store.stringRemovedWhenEmpty("DefaultIdentity -> Nickname"))
				TextField(SettingsText("set-srv-i2"), text: store.string("DefaultIdentity -> AwayNickname"), prompt: Text(SettingsText("set-optional")))
				DefaultIdentityField(title: SettingsText("set-srv-i3"), text: store.stringRemovedWhenEmpty("DefaultIdentity -> Username"))
				DefaultIdentityField(title: SettingsText("set-srv-i4"), text: store.stringRemovedWhenEmpty("DefaultIdentity -> Realname"))
			} header: {
				Text(SettingsText("set-srv-h1"))
			} footer: {
				SettingFooter(text: SettingsText("set-srv-ih"))
			}

			Section(SettingsText("set-srv-h2")) {
				SettingToggle(title: SettingsText("set-srv-j"), isOn: store.bool("AutojoinChannelOnInvite"))

				SettingToggle(title: SettingsText("set-srv-k"), isOn: store.bool("RejoinChannelOnLocalKick"))

				SettingValuePicker(title: SettingsText("set-srv-w1"), help: SettingsText("set-srv-w1h"),
								   selection: store.double("AutojoinDelayAfterIdentification"),
								   values: [0, 1, 2, 3, 5, 10]) { (value) in
					((value == 0) ? SettingsText("set-srv-w10") : seconds(value))
				}

				SettingValuePicker(title: SettingsText("set-srv-w2"), help: SettingsText("set-srv-w2h"),
								   selection: store.double("AutojoinDelayBetweenChannelJoins"),
								   values: [0.5, 1, 2, 3, 5, 10]) { (value) in
					seconds(value)
				}

				SettingValuePicker(title: SettingsText("set-srv-a"), help: SettingsText("set-srv-ah"),
								   selection: store.integer("TrackUserAwayStatusMaximumChannelSize"),
								   values: [0, 100, 200, 300, 500, 1000]) { (value) in
					((value == 0) ? SettingsText("set-srv-a0") : SettingsText("set-srv-an", value))
				}
			}

			Section(SettingsText("set-srv-h3")) {
				SettingToggle(title: SettingsText("set-srv-c"), help: SettingsText("set-srv-ch"),
							  isOn: store.bool("ReplyUnignoredExternalCTCPRequests"))
			}
		}
	}
}

// MARK: - Commands

struct AliasRow: Identifiable
{
	let id = UUID()
	var name: String
	var commands: String
}

struct CommandsSettings: View
{
	@ObservedObject private var store = SettingsStore.shared

	@State private var aliases: [AliasRow] = TDCSettingsBridge.aliases.map { AliasRow(name: $0[0], commands: $0[1]) }

	private func saveAliases()
	{
		TDCSettingsBridge.aliases = aliases.map { [$0.name, $0.commands] }
	}

	private static let allServerCommands: [(String, String)] = [
		("/amsg, /ame", "ApplyCommandToAllConnections -> amsg"),
		("/away", "ApplyCommandToAllConnections -> away"),
		("/nick", "ApplyCommandToAllConnections -> nick"),
		("/clearall", "ApplyCommandToAllConnections -> clearall")
	]

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .commands)
			}

			Section {
				ForEach($aliases) { $alias in
					HStack(spacing: 8) {
						TextField(SettingsText("set-cmd-an"), text: $alias.name, prompt: Text(SettingsText("set-cmd-anp")))
							.labelsHidden()
							.frame(width: 110)
							.onChange(of: alias.name) { _, _ in saveAliases() }

						TextField(alias.name.isEmpty ? SettingsText("set-cmd-ac") : SettingsText("set-cmd-acn", alias.name),
								  text: $alias.commands, prompt: Text(SettingsText("set-cmd-acp")))
							.labelsHidden()
							.onChange(of: alias.commands) { _, _ in saveAliases() }

						if (alias.name.isEmpty == false && TDCSettingsBridge.isValidAliasName(alias.name) == false) {
							Image(systemName: "exclamationmark.triangle.fill")
								.foregroundStyle(.orange)
								.help(SettingsText("set-cmd-ai"))
						}

						Button {
							aliases.removeAll { $0.id == alias.id }

							saveAliases()
						} label: {
							Image(systemName: "minus.circle.fill")
								.foregroundStyle(.secondary)
						}
						.buttonStyle(.plain)
						.help(SettingsText("set-cmd-ar"))
						.accessibilityLabel(alias.name.isEmpty ? SettingsText("set-cmd-ar") : SettingsText("set-cmd-arn", alias.name))
					}
				}

				Button {
					aliases.append(AliasRow(name: "", commands: ""))
				} label: {
					Label(SettingsText("set-cmd-aa"), systemImage: "plus.circle.fill")
				}
				.buttonStyle(.borderless)
			} header: {
				Text(SettingsText("set-cmd-h1"))
			} footer: {
				SettingFooter(text: SettingsText("set-cmd-ah"))
			}

			Section(SettingsText("set-cmd-h2")) {
				SettingToggle(title: SettingsText("set-cmd-m"), help: SettingsText("set-cmd-mh"),
							  isOn: store.bool("FocusSelectionOnMessageCommandExecution"))

				Picker(selection: store.value(get: { TDCSettingsBridge.noticeDestination }, set: { TDCSettingsBridge.noticeDestination = $0 })) {
					Text(SettingsText("set-cmd-n0")).tag(0)
					Text(SettingsText("set-cmd-n1")).tag(1)
					Text(SettingsText("set-cmd-n2")).tag(2)
				} label: {
					SettingLabel(title: SettingsText("set-cmd-n"), help: SettingsText("set-cmd-nh"))
				}

				LabeledContent {
					VStack(alignment: .leading, spacing: 4) {
						ForEach(Self.allServerCommands, id: \.1) { (title, key) in
							Toggle(title, isOn: store.bool(key))
								.toggleStyle(.checkbox)
						}
					}
				} label: {
					SettingLabel(title: SettingsText("set-cmd-e"), help: SettingsText("set-cmd-eh"))
				}
			}

			Section(SettingsText("set-cmd-h3")) {
				TextField(SettingsText("set-cmd-k"), text: store.string("ChannelOperatorDefaultLocalization -> Kick Reason"))

				Picker(SettingsText("set-cmd-b"), selection: store.integer("DefaultBanCommandHostmaskFormat")) {
					Text(SettingsText("set-cmd-b0")).tag(0)
					Text(SettingsText("set-cmd-b1")).tag(1)
					Text(SettingsText("set-cmd-b2")).tag(2)
					Text(SettingsText("set-cmd-b3")).tag(3)
				}
			}

			Section {
				TextField(SettingsText("set-cmd-o1"), text: store.string("IRCopDefaultLocalizaiton -> Kill Reason"))
				TextField(SettingsText("set-cmd-o2"), text: store.string("IRCopDefaultLocalizaiton -> G:Line Reason"))
				TextField(SettingsText("set-cmd-o3"), text: store.string("IRCopDefaultLocalizaiton -> Shun Reason"))
			} header: {
				Text(SettingsText("set-cmd-h4"))
			} footer: {
				SettingFooter(text: SettingsText("set-cmd-oh"))
			}
		}
	}
}

// MARK: - Files

struct FilesSettings: View
{
	@ObservedObject private var store = SettingsStore.shared
	@EnvironmentObject private var model: SettingsModel

	private static let addressMethodKey = "File Transfers -> File Transfer IP Address Detection Method"

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .files)
			}

			Section(SettingsText("set-fil-h1")) {
				LabeledContent {
					Menu {
						Button(SettingsText("set-fil-dc")) {
							if let window = model.window {
								TDCSettingsBridge.chooseDownloadFolder(in: window) { store.objectWillChange.send() }
							}
						}

						Button(SettingsText("set-fil-da")) {
							store.objectWillChange.send()

							TDCSettingsBridge.clearDownloadFolder()
						}
					} label: {
						if let url = TDCSettingsBridge.downloadFolderURL {
							Label(url.lastPathComponent, systemImage: "folder")
						} else {
							Text(SettingsText("set-fil-da"))
						}
					}
					.fixedSize()
				} label: {
					SettingLabel(title: SettingsText("set-fil-d"), help: SettingsText("set-fil-dh"))
				}

				Picker(SettingsText("set-fil-r"), selection: store.integer("File Transfers -> File Transfer Request Reply Action")) {
					Text(SettingsText("set-fil-r2")).tag(2)
					Text(SettingsText("set-fil-r3")).tag(3)
					Text(SettingsText("set-fil-r1")).tag(1)
				}

				SettingToggle(title: SettingsText("set-fil-a"), isOn: store.bool("File Transfers -> Idle System Sleep Prevented During File Transfer"))
			}

			Section(SettingsText("set-fil-h2")) {
				LabeledContent {
					Button(TDCSettingsBridge.uploadDestinationName == nil ? SettingsText("set-fil-us") : SettingsText("set-fil-uc")) {
						if let window = model.window {
							TDCSettingsBridge.editUploadDestination(in: window) { store.objectWillChange.send() }
						}
					}
				} label: {
					SettingLabel(title: (TDCSettingsBridge.uploadDestinationName ?? SettingsText("set-fil-un")), help: SettingsText("set-fil-uh"))
				}

				SettingToggle(title: SettingsText("set-fil-p"), help: SettingsText("set-fil-ph"),
							  isOn: store.value(get: { TDCSettingsBridge.sendsLongPastesToPasteService }, set: { TDCSettingsBridge.sendsLongPastesToPasteService = $0 }))
			}

			Section {
				let method = store.integer(Self.addressMethodKey)

				Picker(selection: method) {
					Text(SettingsText("set-fil-i3")).tag(3)
					Text(SettingsText("set-fil-i1")).tag(1)
					Text(SettingsText("set-fil-i4")).tag(4)
					Text(SettingsText("set-fil-i2")).tag(2)
				} label: {
					SettingLabel(title: SettingsText("set-fil-i"), help: SettingsText("set-fil-ih"))
				}

				if (method.wrappedValue == 2) {
					TextField(SettingsText("set-fil-im"), text: store.string("File Transfers -> File Transfer Manually Entered IP Address"), prompt: Text("192.0.2.1"))
				}

				LabeledContent(SettingsText("set-fil-o")) {
					HStack(spacing: 6) {
						TextField(SettingsText("set-fil-o1"), value: store.value(get: { TDCSettingsBridge.fileTransferPortRangeStart }, set: { TDCSettingsBridge.fileTransferPortRangeStart = $0 }), format: .number.grouping(.never))
							.labelsHidden()
							.textFieldStyle(.roundedBorder)
							.frame(width: 64)

						Text(verbatim: "–")

						TextField(SettingsText("set-fil-o2"), value: store.value(get: { TDCSettingsBridge.fileTransferPortRangeEnd }, set: { TDCSettingsBridge.fileTransferPortRangeEnd = $0 }), format: .number.grouping(.never))
							.labelsHidden()
							.textFieldStyle(.roundedBorder)
							.frame(width: 64)
					}
				}

				SettingToggle(title: SettingsText("set-fil-v"), help: SettingsText("set-fil-vh"),
							  isOn: store.bool("File Transfers -> File Transfer Requests Use Reverse DCC"))
			} header: {
				Text(SettingsText("set-fil-h3"))
			} footer: {
				SettingFooter(text: SettingsText("set-fil-h3h"))
			}
		}
	}
}

// MARK: - Extensions

/* Holds an extension's pane at the pane's size */
final class PluginPaneContainer: NSView
{
	var paneSize = CGSize.zero
}

struct PluginPaneView: NSViewRepresentable
{
	let index: Int

	func makeNSView(context: Context) -> PluginPaneContainer
	{
		let container = PluginPaneContainer()

		if let pane = TDCSettingsBridge.pluginPaneView(at: UInt(index)) {
			pane.removeFromSuperview()

			pane.translatesAutoresizingMaskIntoConstraints = false

			container.paneSize = pane.frame.size

			container.addSubview(pane)

			NSLayoutConstraint.activate([
				pane.topAnchor.constraint(equalTo: container.topAnchor),
				pane.centerXAnchor.constraint(equalTo: container.centerXAnchor),
				pane.widthAnchor.constraint(equalToConstant: pane.frame.width),
				pane.heightAnchor.constraint(equalToConstant: pane.frame.height)
			])
		}

		return container
	}

	func updateNSView(_ nsView: PluginPaneContainer, context: Context)
	{
	}

	/* The container has no size of its own: in the scroll view it stayed
	 empty, and clicks on the pane drawn outside it went nowhere */
	func sizeThatFits(_ proposal: ProposedViewSize, nsView: PluginPaneContainer, context: Context) -> CGSize?
	{
		let paneSize = nsView.paneSize

		return CGSize(width: max(proposal.width ?? paneSize.width, paneSize.width), height: paneSize.height)
	}
}

struct ExtensionsSettings: View
{
	private let paneTitles = TDCSettingsBridge.pluginPaneTitles
	private let commands = TDCSettingsBridge.addonCommands

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .extensions)
			}

			if (paneTitles.isEmpty == false) {
				Section(SettingsText("set-ext-h1")) {
					ForEach(Array(paneTitles.enumerated()), id: \.offset) { (index, title) in
						NavigationLink(title, value: SettingsSubpage.pluginPane(index: index, title: title))
					}
				}
			}

			Section {
				if (commands.isEmpty) {
					Text(SettingsText("set-ext-n"))
						.foregroundStyle(.secondary)
				} else {
					/* One piece each: as one text, a line could break after a "/" */
					SettingsFlowLayout(spacing: 8) {
						ForEach(commands, id: \.self) { command in
							Text("/" + command)
								.textSelection(.enabled)
						}
					}
				}

				LabeledContent {
					Button(SettingsText("set-ext-o")) {
						TDCSettingsBridge.openScriptsFolder()
					}
				} label: {
					SettingLabel(title: SettingsText("set-ext-f"), help: SettingsText("set-ext-fh"))
				}

				LabeledContent {
					Button(SettingsText("set-ext-o")) {
						TDCSettingsBridge.openAddonsFolder()
					}
				} label: {
					SettingLabel(title: SettingsText("set-ext-fa"), help: SettingsText("set-ext-fah"))
				}
			} header: {
				Text(SettingsText("set-ext-h2"))
			}
		}
	}
}

// MARK: - Advanced

struct AdvancedSettings: View
{
	@ObservedObject private var store = SettingsStore.shared
	@EnvironmentObject private var model: SettingsModel

	private static let visibleLimits = [0, 500, 1000, 2500, 5000, 10000, 15000]

	@State private var warningsReset = false

	var body: some View
	{
		Form {
			Section {
				SettingsPageHeader(section: .advanced)
			}

			Section(SettingsText("set-adv-h1")) {
				LabeledContent {
					Button(SettingsText("set-adv-ce")) {
						if let window = model.window {
							TDCSettingsBridge.editCustomStyleSheet(in: window)
						}
					}
				} label: {
					SettingLabel(title: SettingsText("set-adv-c"), help: SettingsText("set-adv-ch"))
				}

				SettingToggle(title: SettingsText("set-adv-r"), help: SettingsText("set-adv-rh"),
							  isOn: store.bool("AutomaticallyReloadCustomThemesWhenTheyChange"))
			}

			Section(SettingsText("set-adv-h2")) {
				let limit = store.value(get: { TDCSettingsBridge.scrollbackVisibleLimit }, set: { TDCSettingsBridge.scrollbackVisibleLimit = $0 })

				Picker(selection: limit) {
					ForEach((Self.visibleLimits.contains(limit.wrappedValue) ? Self.visibleLimits : (Self.visibleLimits + [limit.wrappedValue])), id: \.self) { value in
						Text((value == 0) ? SettingsText("set-adv-vd") : value.formatted()).tag(value)
					}
				} label: {
					SettingLabel(title: SettingsText("set-adv-v"), help: SettingsText("set-adv-vh"))
				}
			}

			Section(SettingsText("set-adv-h3")) {
				SettingToggle(title: SettingsText("set-adv-d"), help: SettingsText("set-adv-dh"),
							  isOn: store.value(get: { TDCSettingsBridge.developerModeEnabled }, set: { TDCSettingsBridge.developerModeEnabled = $0 }))

				LabeledContent {
					Button(SettingsText("set-adv-we")) {
						TDCSettingsBridge.resetSuppressedWarnings()

						warningsReset = true
					}
					.disabled(warningsReset)
				} label: {
					SettingLabel(title: SettingsText("set-adv-w"), help: SettingsText((warningsReset) ? "set-adv-wd" : "set-adv-wh"))
				}

				LabeledContent {
					Button(SettingsText("set-adv-xb"), role: .destructive) {
						if let window = model.window {
							TDCSettingsBridge.resetTextual(in: window)
						}
					}
				} label: {
					SettingLabel(title: SettingsText("set-adv-x"), help: SettingsText((TDCSettingsBridge.licenseManagerBuiltIn) ? "set-adv-xh" : "set-adv-xhs"))
				}
			}
		}
	}
}
