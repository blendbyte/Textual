/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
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

"use strict";

/* ************************************************** */
/*                                                    */
/* DO NOT OVERRIDE ANYTHING BELOW THIS LINE           */
/*                                                    */
/* ************************************************** */

var MessageBuffer = {};
var _MessageBuffer = {};

/* ************************************************** */
/*                   State Tracking                   */
/* ************************************************** */

/* The number of elements in the buffer. 
This count only includes lines (messages). Not other
items that the style may insert into the buffer. */
_MessageBuffer._bufferCurrentSize = 0; /* PRIVATE */

/* When old messages are NOT being loaded, this 
is the number of elements we want to keep. */
_MessageBuffer._bufferSizeSoftLimitDefault = 200; /* PRIVATE */
_MessageBuffer._bufferSizeSoftLimit = _MessageBuffer._bufferSizeSoftLimitDefault; /* PRIVATE */

/* When old messages are being loaded, this 
is the number of elements we want to keep. */
_MessageBuffer._bufferSizeHardLimitDefault = 1000; /* PRIVATE */
_MessageBuffer._bufferSizeHardLimit = _MessageBuffer._bufferSizeHardLimitDefault; /* PRIVATE */

/* The number of lines to fetch when loading old messages.
When old lines are fetched, the number of lines returned 
are also removed from the relevant buffer. */
_MessageBuffer._loadMessagesBatchSize = 200; /* PRIVATE */

/* _MessageBuffer._loadMessages() sets the following properties
when it performs an action. These properties are not used for
anything other than state tracking. If false, new messages are
loaded, else the event is ignored. */
/* The user can scroll downward while messages are still being
loaded from scrolling upward. Therefore, we use a separate 
property to keep track of each type of load. */ 
_MessageBuffer._loadingMessagesBeforeLineDuringScroll = false; /* PRIVATE */
_MessageBuffer._loadingMessagesAfterLineDuringScroll = false; /* PRIVATE */

/* Set to true once we have loaded all old messages. */
_MessageBuffer._bufferTopIsComplete = false; /* PRIVATE */
_MessageBuffer._bufferBottomIsComplete = true; /* PRIVATE */

/* _MessageBuffer._jumpToLine() sets the following property
when it performs an action. */
_MessageBuffer._loadingMessagesDuringJump = false; /* PRIVATE */

/* ************************************************** */
/*                  Line Management                   */
/* ************************************************** */

/* From the end in question: usually the first or second element is the line
(the typing indicator or a session line may come first). The scroller asks
with every scroll event, and a buffer can hold thousands of lines. */
MessageBuffer.firstLineInBuffer = function(buffer) /* PUBLIC */
{
	return _MessageBuffer._lineFromEnd(buffer, false);
};

MessageBuffer.lastLineInBuffer = function(buffer) /* PUBLIC */
{
	return _MessageBuffer._lineFromEnd(buffer, true);
};

_MessageBuffer._lineFromEnd = function(buffer, last) /* PRIVATE */
{
	var selector = "div.line[id^='line-']";

	for (var child = ((last) ? buffer.lastElementChild : buffer.firstElementChild);
		 child !== null;
		 child = ((last) ? child.previousElementSibling : child.nextElementSibling))
	{
		if (child.matches(selector)) {
			return child;
		}

		/* A line inside something else (a group): the first or last one there */
		var lines = child.querySelectorAll(selector);

		if (lines.length > 0) {
			return lines[((last) ? (lines.length - 1) : 0)];
		}
	}

	return undefined;
};

/* ************************************************** */
/*                  Main Buffer                       */
/* ************************************************** */

_MessageBuffer._bufferElementReference = null; /* PRIVATE */

MessageBuffer.bufferElement = function() /* PUBLIC */
{
	if (_MessageBuffer._bufferElementReference === null) {
		_MessageBuffer._bufferElementReference = document.getElementById("messageBuffer");
	}

	return _MessageBuffer._bufferElementReference;
};

_MessageBuffer._quietLiveRegionTimer = null; /* PRIVATE */

_MessageBuffer.quietLiveRegion = function() /* PRIVATE */
{
	var buffer = MessageBuffer.bufferElement();

	buffer.setAttribute("aria-live", "off");

	if (_MessageBuffer._quietLiveRegionTimer) {
		clearTimeout(_MessageBuffer._quietLiveRegionTimer);
	}

	_MessageBuffer._quietLiveRegionTimer = setTimeout(function() {
		_MessageBuffer._quietLiveRegionTimer = null;

		buffer.setAttribute("aria-live", "polite");
	}, 250);
};

MessageBuffer.bufferElementPrepend = function(html, lineNumbers) /* PUBLIC */
{
	return _MessageBuffer.bufferElementInsert("afterbegin", html, lineNumbers);
};

/* Returns false when the lines were not added (older lines are shown) */
MessageBuffer.bufferElementAppend = function(html, lineNumbers) /* PUBLIC */
{
	return _MessageBuffer.bufferElementInsert("beforeend", html, lineNumbers);
};

_MessageBuffer.bufferElementInsert = function(placement, html, lineNumbers) /* PRIVATE */
{
	/* Do not append to bottom if bottom does not reflect
	the most recent state of the buffer. */
	if (_MessageBuffer._bufferBottomIsComplete === false) {
		return false;
	}

	var buffer = MessageBuffer.bufferElement();

	buffer.prepareForMutation();

	/* New lines go above the typing indicator, which stays last */
	var typingIndicator = null;

	if (placement === "beforeend") {
		typingIndicator = document.getElementById("typing-indicator");

		if (typingIndicator) {
			typingIndicator.remove();
		}
	}

	/* Older lines aren't news: VoiceOver isn't told about them as it is
	 about new ones (the live region is quiet while they go in) */
	if (placement !== "beforeend") {
		_MessageBuffer.quietLiveRegion();
	}

	buffer.insertAdjacentHTML(placement, html);

	if (typingIndicator) {
		buffer.appendChild(typingIndicator);
	}

	if (lineNumbers) {
		_MessageBuffer._bufferCurrentSize += lineNumbers.length;

		try {
			_Textual.messageAddedToView(lineNumbers, false);
		} catch (error) {
			console.error(error);
		}

		/* After the new lines joined their groups: the limit counts what is
		 shown, and a burst comes in one batch */
		_MessageBuffer.resizeBufferIfNeeded();
	}

	return true;
};

/* ************************************************** */
/*               Buffer Size Management               */
/* ************************************************** */

MessageBuffer.noteMessageRemovedFromBuffer = function()
{
	_MessageBuffer._adjustCurrentBufferSize(-1);
};

MessageBuffer.noteMessagesRemovedFromBuffer = function(numberRemoved)
{
	_MessageBuffer._adjustCurrentBufferSize(-1 * numberRemoved);
};

_MessageBuffer._adjustCurrentBufferSize = function(byHowMuch)
{
	var newSize = (_MessageBuffer._bufferCurrentSize + byHowMuch);

	if (newSize < 0) {
		newSize = 0;
	} else if (newSize > _MessageBuffer._bufferSizeKeptLimit()) {
		newSize = _MessageBuffer._bufferSizeKeptLimit();
	}

	_MessageBuffer._bufferCurrentSize = newSize;
};

/* Allow user to set a custom buffer limit */
_MessageBuffer.setBufferLimit = function(limit) /* PRIVATE */
{
	if (limit < 100 || limit > 50000) {
		_MessageBuffer._bufferSizeSoftLimit = _MessageBuffer._bufferSizeSoftLimitDefault;
		_MessageBuffer._bufferSizeHardLimit = _MessageBuffer._bufferSizeHardLimitDefault;
	} else {
		_MessageBuffer._bufferSizeSoftLimit = limit;

		/* Room for what is loaded while scrolling: trimming it to a very low
		 limit would remove the line the view is anchored to */
		_MessageBuffer._bufferSizeHardLimit = Math.max(limit, (_MessageBuffer._loadMessagesBatchSize * 2));
	}
};

/* Determine whether buffer should be resized depending on status. */
_MessageBuffer.resizeBufferIfNeeded = function() /* PRIVATE */
{
	/* We remove lines under the conditions:
	1. Size limit must be exceeded. 
	2. When user is not scrolled, we remove from the top of the buffer.
	3. When user is scrolled below 50% of the scrollable area, then we
	   remove from the bottom of the buffer.
	4. When user is scrolled above 50% of the scrollable area, then we
	   remove form the top of the buffer. */

	/* Enforce soft limit for #2 */
	if (_MessageBuffer.scrolledToBottomOfBuffer()) {
		_MessageBuffer.enforceSoftLimit(true);

		return;
	}

	/* Enforce hard limit for #3 and #4 */
	var scrollPercent = TextualScroller.percentScrolled();

	var removeFromTop = (scrollPercent > 50.0);

	_MessageBuffer.enforceHardLimit(removeFromTop);
};

_MessageBuffer.enforceSoftLimit = function(fromTop) /* PRIVATE */
{
	_MessageBuffer._enforceShownLimit(_MessageBuffer._bufferSizeSoftLimit, fromTop);
};

_MessageBuffer.enforceHardLimit = function(fromTop) /* PRIVATE */
{
	_MessageBuffer._enforceShownLimit(_MessageBuffer._bufferSizeHardLimit, fromTop);
};

/* Lines shown: lines that aren't hidden or folded away, and summaries */
_MessageBuffer._shownLineCount = function() /* PRIVATE */
{
	var shownCount = 0;

	for (var child = MessageBuffer.bufferElement().firstElementChild; child !== null; child = child.nextElementSibling) {
		if (_EventGroups.isShownLine(child)) {
			shownCount += 1;
		}
	}

	return shownCount;
};

/* Given number of lines added: enforce limit and remove from top or bottom.
 Only lines the view shows count: joins and quits folded into a summary (one
 line) or hidden by the Events setting take no room, and a busy channel's would
 otherwise push every message out and leave the summary alone in the view.
 No more than _bufferSizeKeptLimit() lines are kept in all.
 Lines shown within a screen of the view stay, and so do the hidden lines
 between them: where thousands of lines show less than a screen (joins, quits
 and away lines hidden in a quiet channel), the limits took the lines on
 screen, the view was left at the end of what remained, and loading at that
 end took the lines at the other, back and forth. */
_MessageBuffer._enforceShownLimit = function(limit, fromTop) /* PRIVATE */
{
	if (_MessageBuffer._bufferCurrentSize <= limit) {
		return;
	}

	var buffer = MessageBuffer.bufferElement();

	var shownCount = _MessageBuffer._shownLineCount();

	var keptCount = _MessageBuffer._bufferCurrentSize;

	var keptLimit = _MessageBuffer._bufferSizeKeptLimit();

	var countedCount = 0;

	var numberToRemove = 0;

	for (var child = ((fromTop) ? buffer.firstElementChild : buffer.lastElementChild);
		 child !== null && (shownCount > limit || keptCount > keptLimit);
		 child = ((fromTop) ? child.nextElementSibling : child.previousElementSibling))
	{
		var shown = _EventGroups.isShownLine(child);

		if (shown && _MessageBuffer._isNearView(child)) {
			break;
		}

		if (shown) {
			shownCount -= 1;
		}

		if (_EventGroups._isLine(child)) {
			keptCount -= 1;

			countedCount += 1;
		}

		/* Up to a line that shows: hidden lines go with the one past them.
		 From the top, a summary comes before the lines it folds away. */
		if (shown && (_EventGroups._isLine(child) || fromTop === false)) {
			numberToRemove = countedCount;
		}
	}

	if (numberToRemove > 0) {
		_MessageBuffer.resizeBuffer(numberToRemove, fromTop);
	}
};

/* Whether the element shows within a screen above or below what the view
 shows. A hidden view isn't asked: that makes it lay out. */
_MessageBuffer._isNearView = function(element) /* PRIVATE */
{
	var scrolledElement = _TextualScroller._scrolledElement;

	if (!scrolledElement || document.hidden) {
		return false;
	}

	var rects = element.getClientRects();

	if (rects.length === 0) {
		return false;
	}

	var viewTop = ((_TextualScroller._scrolledElementIsPage) ? 0 : scrolledElement.getBoundingClientRect().top);

	var viewHeight = scrolledElement.clientHeight;

	return (rects[rects.length - 1].bottom > (viewTop - viewHeight) && rects[0].top < (viewTop + (viewHeight * 2)));
};

/* Lines kept in all, shown or not (_enforceShownLimit): room for a channel
 whose lines are mostly hidden, as one where four in five are away and back */
_MessageBuffer._bufferSizeKeptLimit = function() /* PRIVATE */
{
	return (Math.max(_MessageBuffer._bufferSizeHardLimit, _MessageBuffer._bufferSizeHardLimitDefault) * 5);
};

/* Lines one load brings at most, shown or not: half of what is kept, so the
 lines next to them stay */
_MessageBuffer._loadMessagesTotalLimit = function() /* PRIVATE */
{
	return (_MessageBuffer._bufferSizeKeptLimit() / 2);
};

/* Whether a loaded line shows: Settings hides kinds of lines by their
 data-line-type, and disconnects by data-command (_EventGroups.displayKind) */
_MessageBuffer._renderedLineIsShown = function(renderedMessage) /* PRIVATE */
{
	var html = (renderedMessage.html || "");

	var lineType = /data-line-type="([^"]*)"/.exec(html);

	if (lineType === null) {
		return true;
	}

	var command = /data-command="([^"]*)"/.exec(html);

	var kind = _EventGroups.displayKind(lineType[1], ((command) ? command[1] : null));

	return (_EventGroups.display[kind] !== "hide");
};

_MessageBuffer.resizeBuffer = function(numberToRemove, fromTop) /* PRIVATE */
{
	if (numberToRemove <= 0) {
		throw "Silly number to remove";
	}

	var lineNumbers = new Array();

	var buffer = MessageBuffer.bufferElement();

	buffer.prepareForMutation();

	var numberRemoved = 0;

	/* To avoid an infinite loop by never having a 
	firstChild or lastChild that is a line, we use
	siblings and break when there are none left. */
	var currentElement = null;
	var nextElement = null;

	do {
		if (currentElement === null) {
			if (fromTop) {
				currentElement = buffer.firstChild;
			} else {
				currentElement = buffer.lastChild;
			}
		} else {
			currentElement = nextElement;
		}

		if (currentElement === null) {
			break;
		}

		if (fromTop) {
			nextElement = currentElement.nextElementSibling;
		} else {
			nextElement = currentElement.previousElementSibling;
		}

		var elementId = currentElement.id;

		if (elementId && elementId.indexOf("line-") === 0) {
			/* We wait until the next line element before 
			exiting loop so that we can remove markers or
			anything related to lines that were removed. */
			if (numberRemoved >= numberToRemove) {
				break;
			}

			lineNumbers.push(elementId);

			numberRemoved += 1;
		} else if (fromTop && numberRemoved >= numberToRemove && currentElement.classList && currentElement.classList.contains("date_indicator")) {
			/* The date line of the first line that stays */
			break;
		}

		currentElement.remove();
	} while (true); // lol, I know.

	if (fromTop) {
		_MessageBuffer._bufferTopIsComplete = false;
	} else {
		_MessageBuffer._bufferBottomIsComplete = false;
	}

	var lineNumbersCount = lineNumbers.length;

	if (lineNumbersCount > 0) {
		_MessageBuffer._bufferCurrentSize -= lineNumbersCount;

		_Textual.messageRemovedFromView(lineNumbers);
	}

};

/* Timer set once user scrolls back to the bottom. */
/* Timer is used in case user scrolls back up shortly after. */
_MessageBuffer._bufferHardLimitResizeTimer = null; /* PRIVATE */

_MessageBuffer.cancelHardLimitResize = function() /* PRIVATE */
{
	if (_MessageBuffer._bufferHardLimitResizeTimer === null) {
		return;
	}

	clearTimeout(_MessageBuffer._bufferHardLimitResizeTimer);

	_MessageBuffer._bufferHardLimitResizeTimer = null;
};

_MessageBuffer.scheduleHardLimitResize = function() /* PRIVATE */
{
	if (_MessageBuffer._bufferHardLimitResizeTimer !== null) {
		return;
	}

	/* Do not create timer if we are scrolling programmatically */
	if (_MessageBuffer._loadingMessagesDuringJump) {
		return;
	}

	/* No need to create timer if we haven't exceeded hard limit. */
	if (_MessageBuffer._bufferCurrentSize <= _MessageBuffer._bufferSizeSoftLimit) {
		return;
	}

	/* Do not create timer if we aren't at the true bottom. */
	if (_MessageBuffer.scrolledToBottomOfBuffer() === false) {
		return;
	}

	/* Create timer */
	_MessageBuffer._bufferHardLimitResizeTimer =
	setTimeout(function() {
		console.log("Buffer hard limit resize timer fired");

		_MessageBuffer._bufferHardLimitResizeTimer = null;

		_MessageBuffer.enforceSoftLimit(true);
	}, 5000);

	console.log("Buffer hard limit resize timer started");
};

/* ************************************************** */
/*                  Load Messages                     */
/* ************************************************** */

/* This function picks the best line to load old messages next to.
 toFillView: loaded only because the lines don't fill the view (loadMessagesToFillView) */
_MessageBuffer.loadMessagesDuringScroll = function(before, toFillView) /* PRIVATE */
{
	/* _MessageBuffer._loadMessages() is only called during scroll events by
	the user. We keep track of a request is already active then so that we
	do not keep sending them out while the user waits for one to finish. */
	if (_MessageBuffer._loadingMessagesDuringJump) {
		console.log("Cancelled request to load messages because another request is active");

		return;
	}

	if (before) 
	{
		if (Textual.finishedLoadingHistory === false) {
			console.log("Cancelled request to load messages above line because history isn't loaded");

			return;
		}

		if (_MessageBuffer._loadingMessagesBeforeLineDuringScroll) {
			console.log("Cancelled request to load messages above line because another request is active");

			return;
		}

		if (_MessageBuffer._bufferTopIsComplete) {
			console.log("Cancelled request to load messages because there is nothing new to load");

			return;
		}
	}
	else // before
	{
		if (_MessageBuffer._loadingMessagesAfterLineDuringScroll) {
			console.log("Cancelled request to load messages below line because another request is active");

			return;
		}

		if (_MessageBuffer._bufferBottomIsComplete) {
			console.log("Cancelled request to load messages because there is nothing new to load");

			return;
		}
	}

	/* Find first line */	
	var buffer = MessageBuffer.bufferElement();

	var line = null;

	if (before) {
		line = MessageBuffer.firstLineInBuffer(buffer);
	} else {
		line = MessageBuffer.lastLineInBuffer(buffer);
	}

	/* There is nothing in either buffer */
	if (!line) {
		console.log("No line to load from");

		return;
	}

	/* Load messages */
	if (before) {
		_MessageBuffer._loadingMessagesBeforeLineDuringScroll = true;
	} else {
		_MessageBuffer._loadingMessagesAfterLineDuringScroll = true;
	}

	var lineNumberContents = line.id.lineNumberContents();

	_MessageBuffer.loadMessagesDuringScrollWithPayload(
		{
			"before" : before,
			"line" : line,
			"lineNumberContents" : lineNumberContents,
			"toFillView" : (toFillView === true)
		}
	);
};

/* Given a line we want to load old messages next to, we do so. */
_MessageBuffer.loadMessagesDuringScrollWithPayload = function(requestPayload) /* PRIVATE */
{
	var before = requestPayload.before;
	var line = requestPayload.line;
	var lineNumberContents = requestPayload.lineNumberContents;

	var batchSize = _MessageBuffer._loadMessagesBatchSize;

	/* Lines Settings hides (away and back by default) take no room: batches
	 are asked for until a batch's worth of lines shows, the lines run out, or
	 _loadMessagesTotalLimit() came in all. In a channel of mostly hidden lines,
	 a batch showed a few lines, and scrolling back loaded and moved the view
	 again and again. All of them go in at once. */
	var collected = [];

	var shownCount = 0;

	/* With the line's time: once the scrollback no longer has the line
	 (trimmed to its limit), the app finds where it was in the archive */
	var fetchBatch = (function(fromLineNumber, fromLineTime) {
		console.log("Loading messages before (" + before  + ") line " + fromLineNumber);

		if (before) {
			appPrivate.renderMessagesBefore(fromLineNumber, batchSize, fromLineTime, batchCallback);
		} else {
			appPrivate.renderMessagesAfter(fromLineNumber, batchSize, fromLineTime, batchCallback);
		}
	});

	var batchCallback = (function(renderedMessages) {
		/* Nothing (null) when the app turned the request down */
		var batch = (renderedMessages || []);

		collected = ((before) ? batch.concat(collected) : collected.concat(batch));

		for (var i = 0; i < batch.length; i++) {
			if (_MessageBuffer._renderedLineIsShown(batch[i])) {
				shownCount += 1;
			}
		}

		/* Fewer lines than asked for: there are no more */
		var reachedEnd = (batch.length < batchSize);

		var next = ((before) ? batch[0] : batch[batch.length - 1]);

		if (reachedEnd === false &&
			shownCount < batchSize &&
			collected.length < _MessageBuffer._loadMessagesTotalLimit() &&
			next && next.lineNumber)
		{
			/* What came so far goes in if asking for more fails: the request
			 has to end, else every later one is turned away */
			try {
				fetchBatch(next.lineNumber, next.timestamp);

				return;
			} catch (error) {
				console.error(error);
			}
		}

		requestPayload.renderedMessages = collected;
		requestPayload.reachedEnd = reachedEnd;

		_TextualScroller.performWhenSafeToMoveView(function() {
			try {
				_MessageBuffer.loadMessagesDuringScrollWithPayloadPostflight(requestPayload);
			} finally {
				_MessageBuffer.removeLoadingIndicator(line);
			}
		});
	});

	/* Define logic that will be performed when 
	are are ready to load the messages. */
	var loadMessagesLogic = (function() {
		fetchBatch(lineNumberContents, parseFloat(line.dataset.timestamp));
	});

	/* Present loading indicator then trigger logic. */
	_MessageBuffer.addLoadingIndicator(before, line, loadMessagesLogic);
};

/* Postflight for loading old messages */
_MessageBuffer.loadMessagesDuringScrollWithPayloadPostflight = function(requestPayload) /* PRIVATE */
{
	var before = requestPayload.before;

	/* Even if adding the lines throws, the request ends: else every later
	 one is turned away as "another request is active" and nothing loads */
	try {
		_MessageBuffer.insertMessagesLoadedDuringScroll(requestPayload);
	} finally {
		if (before) {
			_MessageBuffer._loadingMessagesBeforeLineDuringScroll = false;
		} else {
			_MessageBuffer._loadingMessagesAfterLineDuringScroll = false;
		}
	}

	_MessageActions.updateJumpToPresent();

	/* Newer lines that are all hidden (joins, quits and away lines in a quiet
	 channel) leave the view at the bottom: newer ones again, else it stopped
	 there, showing Jump to Present, until the next scroll */
	if (before) {
		_MessageBuffer.loadMessagesToFillView();
	} else if (_MessageBuffer._isScrolledNearBottom()) {
		_MessageBuffer.loadMessagesDuringScroll(false);
	}
};

_MessageBuffer.insertMessagesLoadedDuringScroll = function(requestPayload) /* PRIVATE */
{
	/* Payload state */
	var before = requestPayload.before;
	var line = requestPayload.line;
	var renderedMessages = requestPayload.renderedMessages;

	var lineNumbers = null;
	var html = null;

	/* Perform logging */
	var renderedMessagesCount = renderedMessages.length;

	console.log("Request to load messages for " + line.id + " returned " + renderedMessagesCount + " results");

	/* New lines trimmed the line they belong next to away while they loaded
	 (a busy channel's joins and quits): inserting next to it threw, and put
	 anywhere else they would leave a gap. They are dropped; the next request
	 starts from the line now at that end. */
	if (MessageBuffer.bufferElement().contains(line) === false) {
		console.log("Dropped the messages loaded next to " + line.id + ": it left the buffer");

		return;
	}

	var wasScrolledToBottom = TextualScroller.isScrolledToBottom();

	/* Where a line that stays put is on screen, so what is shown can be kept
	 there once the lines go in */
	var scrollAnchor = _MessageBuffer._scrollAnchorAtOrAfterLine(line);

	var scrollAnchorTop = ((scrollAnchor) ? _MessageBuffer._scrollAnchorRect(scrollAnchor).top : 0);

	if (renderedMessagesCount > 0) {
		/* Array which will house every line number that was loaded. 
		The style needs this information so it can perform whatever action. */
		lineNumbers = new Array();

		/* Array which will house every segment of HTML to append. */
		html = new Array();

		/* Process result */
		for (var i = 0; i < renderedMessagesCount; i++) {
			var renderedMessage = renderedMessages[i];

			var lineNumber = renderedMessage.lineNumber;

			if (lineNumber) {
				lineNumbers.push(renderedMessage.lineNumber);
			}

			html.push(renderedMessage.html);
		}

		/* Append HTML */
		var htmlString = html.join("");

		/* Older or newer lines loaded while scrolling aren't new: not announced */
		_MessageBuffer.quietLiveRegion();

		if (before) {
			line.prepareForMutation();

			/* Above the first line's date line too, which belongs to it */
			var anchor = line;

			while (anchor.previousElementSibling && anchor.previousElementSibling.classList.contains("date_indicator")) {
				anchor = anchor.previousElementSibling;
			}

			anchor.insertAdjacentHTML('beforebegin', htmlString);
		} else {
			line.insertAdjacentHTML('afterend', htmlString);
		}

		_MessageBuffer._bufferCurrentSize += lineNumbers.length;
	} // renderedMessagesCount > 0

	/* A batch came with fewer lines than asked for: we can probably make
	a best guess that we have loaded all the messages that are available. */
	if (requestPayload.reachedEnd) {
		if (before) {
			_MessageBuffer._bufferTopIsComplete = true;
		} else {
			_MessageBuffer._bufferBottomIsComplete = true;
		}
	}

	if (renderedMessagesCount > 0) {
		/* What was shown stays where it was, to the pixel: older lines load
		 while there is still some way to scroll up, and the scrolling goes on
		 into them. Lining the old first line up with the top made the view
		 jump and stopped the scrolling. Returns false when the line it keeps
		 in place is gone. */
		var keepViewInPlace = (function() {
			if (requestPayload.toFillView) {
				if (wasScrolledToBottom) {
					TextualScroller.scrollToBottom();
				}

				return true;
			}

			if (!scrollAnchor || MessageBuffer.bufferElement().contains(scrollAnchor) === false) {
				return false;
			}

			/* Now, not a frame later: it hides the date line the old first
			 line had, which is a day the new lines show already */
			_ChatElements.tidy();

			var scrollAnchorRect = _MessageBuffer._scrollAnchorRect(scrollAnchor);

			var scrollShift = ((scrollAnchorRect) ? (scrollAnchorRect.top - scrollAnchorTop) : 0);

			/* By how much, not to where: while the trackpad still scrolls,
			 WebKit adds it to the position it has by then, where a position
			 read here is a few frames old and set it back */
			if (scrollShift !== 0) {
				_TextualScroller._scrolledElement.scrollBy(0, scrollShift);
			}

			return true;
		});

		/* Before the limit: it keeps the lines near the view, and lines that
		 went in above had pushed the lines shown a screen or more down, where
		 they were taken, and the view was left at the end of what remained */
		keepViewInPlace();

		/* Enforce size limit. This function expects the count to already be 
		incremented which is why we call it AFTER the append. */
		/* Value of before is reversed because we want to remove from the
		opposite of where we added. */
		_MessageBuffer.enforceHardLimit(!before);

		/* Cancel any mutations already queued so that we don't scroll. */
		/* Place after resizeBuffer() because that triggers a mutation. */
		line.cancelMutation();

		/* Post line numbers so style can do something with them. */
		try {
			_Textual.messageAddedToView(lineNumbers, true);
		} catch (error) {
			console.error(error);			
		}

		/* Again: lines taken above moved it */
		if (keepViewInPlace()) {
			/* Kept in place */
		} else if (before) {
			_EventGroups.visibleElementForLine(line).scrollIntoViewAlignTop();
		} else {
			_EventGroups.visibleElementForLine(line).scrollIntoViewAlignBottom();
		}
	} // renderedMessagesCount > 0

	/* Toggle automatic scrolling */
	/* Call after resize so that it has latest state of bottom. */
	_MessageBuffer.toggleAutomaticScrolling();
};

/* Older lines load when the view is scrolled to its top, which it can't be
 while its lines don't fill it (a busy channel's joins and quits fold into one
 summary line): then they load until there is half a view to scroll up to, the
 scrollback has no more, or the next batch would go over the hard limit, where
 loading older lines removes the newest. Hidden lines don't stop it: where
 thousands of them show less than a screen, the view had nothing to scroll and
 loaded nothing more (the lines on screen stay, _enforceShownLimit). */
_MessageBuffer.loadMessagesToFillView = function() /* PRIVATE */
{
	if (Textual.finishedLoadingHistory === false || _MessageBuffer._bufferTopIsComplete) {
		return;
	}

	if ((_MessageBuffer._shownLineCount() + _MessageBuffer._loadMessagesBatchSize) > _MessageBuffer._bufferSizeHardLimit) {
		return;
	}

	var scrolledElement = _TextualScroller._scrolledElement;

	if (!scrolledElement) {
		return;
	}

	if ((scrolledElement.scrollHeight - scrolledElement.clientHeight) >= (window.innerHeight / 2)) {
		return;
	}

	_MessageBuffer.loadMessagesDuringScroll(true, true);
};

_MessageBuffer.loadMessagesWithJump = function(lineNumber, callbackFunction) /* PRIVATE */
{
	/* Safety checks */
	if (_MessageBuffer._loadingMessagesDuringJump) {
		console.log("Cancelled request to load messages because another request is active");

		callbackFunction(false);

		return;
	}

	if (Textual.finishedLoadingHistory === false) {
		console.log("Cancelled request to load messages because history isn't loaded");

		callbackFunction(false);

		return;
	}

	if (_MessageBuffer._loadingMessagesBeforeLineDuringScroll ||
		_MessageBuffer._loadingMessagesAfterLineDuringScroll) 
	{
		console.log("Cancelled request to load messages because another request is active");

		callbackFunction(false);

		return;
	}

	/* A message past the scrollback (message archive) can be loaded although
	everything of the scrollback is */
	var fromArchive = (lineNumber.lineNumberContents().indexOf("archive-") === 0);

	if (_MessageBuffer._bufferTopIsComplete &&
		_MessageBuffer._bufferBottomIsComplete &&
		fromArchive === false) 
	{
		console.log("Cancelled request to load messages because there is nothing new to load");

		callbackFunction(false);

		return;
	}

	/* This function may be called without scrolling which means we
	should cancel the resize timer. */
	_MessageBuffer.cancelHardLimitResize();

	/* The line does not exist in the buffer, which means we have to 
	load it. When we load the message, we also load X number of messages
	above it and X number of messages below it. */
	/* When jumping, we do not use the message buffer loading indicator
	because the user does not require a visual indicator. */
	_MessageBuffer._loadingMessagesDuringJump = true;

	var lineNumberContents = lineNumber.lineNumberContents();

	var requestPayload = {
		"lineNumberContents" : lineNumberContents,
		"lineNumberStandardized" : lineNumber,
		"callbackFunction" : callbackFunction
	};

	console.log("Loading line " + lineNumberContents);

	appPrivate.renderMessageWithSiblings(
		lineNumberContents,

		_MessageBuffer._loadMessagesBatchSize, // load X above
		_MessageBuffer._loadMessagesBatchSize, // load X below

		(function(renderedMessages) {
			requestPayload.renderedMessages = renderedMessages;

			_MessageBuffer.loadMessagesWithJumpPostflight(requestPayload);
		})
	);
};

_MessageBuffer.loadMessagesWithJumpPostflight = function(requestPayload) /* PRIVATE */
{
	/* Payload state */
	var callbackFunction = requestPayload.callbackFunction;
	var lineNumberContents = requestPayload.lineNumberContents;
	var lineNumberStandardized = requestPayload.lineNumberStandardized;
	var renderedMessages = requestPayload.renderedMessages;

	var lineNumbers = null;
	var html = null;

	/* Perform logging */
	var renderedMessagesCount = renderedMessages.length;

	console.log("Request to load messages for " + lineNumberContents + " returned " + renderedMessagesCount + " results");

	/* Even if something below throws, the jump ends and the caller hears of it */
	var jumped = false;

	try {
		if (renderedMessagesCount > 0) {
			/* Array which will house every line number that was loaded. 
			The style needs this information so it can perform whatever action. */
			lineNumbers = new Array();

			/* Array which will house every segment of HTML to append. */
			html = new Array();

			/* Process result */
			for (var i = 0; i < renderedMessagesCount; i++) {
				var renderedMessage = renderedMessages[i];

				var lineNumber = renderedMessage.lineNumber;

				if (lineNumber) {
					lineNumbers.push(renderedMessage.lineNumber);
				}

				html.push(renderedMessage.html);
			}

			/* When we jump to a line that is not visible, we replace 
			the entire buffer with the rendered messages. This avoids 
			the hassle of having to navigate the DOM merging lines. 
			This may change in the future based on user feedback,
			but for now this is acceptable. */

			/* Append HTML */
			var htmlString = html.join("");

			var buffer = MessageBuffer.bufferElement();

			/* The page jumped to isn't new either */
			_MessageBuffer.quietLiveRegion();

			buffer.insertAdjacentHTML('afterbegin', htmlString);

			/* Resize the buffer by removing messages from the bottom
			so that the only lines that remain are those appended. */
			if (_MessageBuffer._bufferCurrentSize > 0) {
				_MessageBuffer.resizeBuffer(_MessageBuffer._bufferCurrentSize, false);
			}

			/* Cancel any mutations already queued so that we don't scroll. */
			/* Place after resizeBuffer() because that triggers a mutation. */
			buffer.cancelMutation();

			/* Update buffer size to include appended lines. */
			_MessageBuffer._bufferCurrentSize += lineNumbers.length;

			/* A new stretch of lines: whether there is more above or below it is
			not known yet. An earlier "nothing more above" kept scrolling up from
			loading anything after Jump to Present. */
			_MessageBuffer._bufferTopIsComplete = false;
			_MessageBuffer._bufferBottomIsComplete = false;

			/* Post line numbers so style can do something with them. */
			try {
				_Textual.messageAddedToView(lineNumbers, true);
			} catch (error) {
				console.error(error);			
			}

			/* Toggle automatic scrolling */
			/* Call after resize so that it has latest state of bottom. */
			_MessageBuffer.toggleAutomaticScrolling();
		} // renderedMessagesCount > 0

		/* Try jumping to line */
		jumped = Textual.scrollToElement(lineNumberStandardized);
	} finally {
		/* Flush state and inform callback of result */
		_MessageBuffer._loadingMessagesDuringJump = false;

		_MessageActions.updateJumpToPresent();

		callbackFunction(jumped);
	}
};

/* Jump to Present loaded the newest lines: new lines are added again and
the view follows them */
_MessageBuffer.reachedPresent = function() /* PRIVATE */
{
	_MessageBuffer._bufferBottomIsComplete = true;

	_MessageBuffer.toggleAutomaticScrolling();

	TextualScroller.scrollToBottom();

	_MessageActions.updateJumpToPresent();
};

/* ************************************************** */
/*                Loading Indicator                   */
/* ************************************************** */

/* "Loading earlier messages…" floats at the top of the chat (chatElements.js) */
_MessageBuffer.addLoadingIndicator = function(before, toLine, callbackFunction) /* PRIVATE */
{
	_ChatElements.loadingStarted();

	callbackFunction();
};

_MessageBuffer.removeLoadingIndicator = function(fromLine) /* PRIVATE */
{
	_ChatElements.loadingFinished();
};

/* ************************************************** */
/*                  Scrolling                         */
/* ************************************************** */

/* The first line on screen at or below this one, kept where it is while the
 new lines go in above. Close by: one far below (a quiet channel's joins and
 quits up to the next message) went when the newest lines were trimmed, and
 the view jumped. A line folded into a group shows as the group's summary,
 which regrouping replaces when the new lines join the group. */
_MessageBuffer._scrollAnchorAtOrAfterLine = function(line) /* PRIVATE */
{
	for (var element = line; element !== null; element = element.nextElementSibling) {
		if (_EventGroups._isLine(element) === false) {
			continue;
		}

		var rect = _MessageBuffer._scrollAnchorRect(element);

		if (rect !== null && rect.bottom > 0) {
			return element;
		}
	}

	return null;
};

/* Where the line shows on screen (its group's summary while folded), or null */
_MessageBuffer._scrollAnchorRect = function(line) /* PRIVATE */
{
	var rects = _EventGroups.visibleElementForLine(line).getClientRects();

	return ((rects.length > 0) ? rects[0] : null);
};

/* Older lines are asked for a screen before the top, so they are there by
 the time the scrolling gets to it */
_MessageBuffer._isScrolledNearTop = function() /* PRIVATE */
{
	var scrolledElement = _TextualScroller._scrolledElement;

	return (scrolledElement.scrollTop <= scrolledElement.clientHeight);
};

/* Newer lines too, a screen before the bottom */
_MessageBuffer._isScrolledNearBottom = function() /* PRIVATE */
{
	var scrolledElement = _TextualScroller._scrolledElement;

	return ((scrolledElement.scrollHeight - scrolledElement.scrollTop - scrolledElement.clientHeight) <= scrolledElement.clientHeight);
};

/* Scrolling */
_MessageBuffer._documentScrolledCallback = function(scrolledUpward) /* PRIVATE */
{
	if (scrolledUpward) {
		if (_MessageBuffer._isScrolledNearTop()) {
			_MessageBuffer.loadMessagesDuringScroll(true);
		}

		_MessageBuffer.cancelHardLimitResize();
	}

	if (scrolledUpward === false && _MessageBuffer._isScrolledNearBottom()) {
		_MessageBuffer.loadMessagesDuringScroll(false);
	}

	if (scrolledUpward === false && TextualScroller.isScrolledToBottom()) {
		_MessageBuffer.scheduleHardLimitResize();
	}
};

/* Scrolling on at the top or the bottom, or in a view its lines don't fill:
 there the view doesn't move, and no scroll event comes. Lines that were all
 hidden (joins, quits and away lines in a quiet channel), or a page that got
 shorter, left the view there with more lines to load, and Jump to Present
 showed at a bottom with no way to scroll down. Each turn of the wheel or
 swipe asks again. */
_MessageBuffer._wheelScrolledCallback = function(event) /* PRIVATE */
{
	if (!_TextualScroller._scrolledElement || event.deltaY === 0) {
		return;
	}

	if (event.deltaY < 0) {
		if (_MessageBuffer._bufferTopIsComplete === false &&
			_MessageBuffer._loadingMessagesBeforeLineDuringScroll === false &&
			_MessageBuffer._isScrolledNearTop())
		{
			_MessageBuffer.loadMessagesDuringScroll(true);
		}
	} else {
		if (_MessageBuffer._bufferBottomIsComplete === false &&
			_MessageBuffer._loadingMessagesAfterLineDuringScroll === false &&
			_MessageBuffer._isScrolledNearBottom())
		{
			_MessageBuffer.loadMessagesDuringScroll(false);
		}
	}
};

_MessageBuffer._documentScrolledUpwardCallback = function() /* PRIVATE */
{
	_MessageBuffer._documentScrolledCallback(true);
};

_MessageBuffer._documentScrolledDownwardCallback = function() /* PRIVATE */
{
	_MessageBuffer._documentScrolledCallback(false);
};

_MessageBuffer._automaticScrollingEnabled = true; /* PRIVATE */

_MessageBuffer.toggleAutomaticScrollingOn = function(turnOn) /* PRIVATE */
{
	if (_MessageBuffer._automaticScrollingEnabled !== turnOn) {
		_MessageBuffer._automaticScrollingEnabled = turnOn;
	} else {
		return;
	}

	if (turnOn) {
		appPrivate.setAutomaticScrollingEnabled(true);
	} else {
		appPrivate.setAutomaticScrollingEnabled(false);
	}
};

_MessageBuffer.toggleAutomaticScrolling = function() /* PRIVATE */
{
	_MessageBuffer.toggleAutomaticScrollingOn(_MessageBuffer._bufferBottomIsComplete);
};

_MessageBuffer.scrolledToBottomOfBuffer = function() /* PRIVATE */
{
	return (_MessageBuffer._bufferBottomIsComplete &&
			TextualScroller.isScrolledToBottom());
};

MessageBuffer.jumpToLine = function(lineNumber, callbackFunction) /* PUBLIC */
{
	var lineNumberStandardized = lineNumber.standardizedLineNumber();

	if (Textual.scrollToElement(lineNumberStandardized)) {
		callbackFunction(true);

		return;
	}

	_MessageBuffer.loadMessagesWithJump(lineNumberStandardized, callbackFunction);
};

/* Bind to events */
document.addEventListener("scrolledUpward", _MessageBuffer._documentScrolledUpwardCallback, false);
document.addEventListener("scrolledDownward", _MessageBuffer._documentScrolledDownwardCallback, false);

window.addEventListener("wheel", _MessageBuffer._wheelScrolledCallback, {"passive" : true});
