# Notifications

This document says when a Zedu user should be notified about a message, and when they shouldn't. It follows Slack, which is the target for Zedu's behaviour, and lists where the desktop app and the backend fall short today.

The desktop makes the decision in one place: `decideNotification` in `lib/features/dms/domain/notification_decision.dart`. `NotificationService.decide` builds that function's inputs from the app's state. The CLI (`--notify-watch`) and the end-to-end suite `test/e2e/notifications.ps1` call the same code, so the rules below are tested as the app runs them.

## Words used here

- **Banner**: the desktop notification (toast) with a sound.
- **Push**: the mobile push notification (FCM/APNs).
- **Badge**: the count on a conversation in the sidebar, and on the app icon.
- **Bold**: a conversation shown in bold in the sidebar because it has unread messages, without a count.
- **On screen**: the conversation is open in the Zedu window *and* that window has the focus.
- **Participant** in a thread: the person who started it, anyone who replied, and anyone mentioned in it.

## The rules

### 1. What notifies by default

| Event | Banner | Badge | Bold |
|---|---|---|---|
| Direct message (1:1) | Yes | Yes | Yes |
| Group direct message | Yes | Yes | Yes |
| @mention of you in a channel | Yes | Yes | Yes |
| @channel or @everyone in a channel you're in | Yes | Yes | Yes |
| @here in a channel | Only if you're active (online) | Yes | Yes |
| Plain channel message | No | No | Yes |
| Reply in a thread you're a participant in | Yes | Threads view count | No |
| Reply in a thread you're not part of | No | No | No |
| @channel / @here / @everyone inside a thread reply | No | No | No |
| Mention of a user group you belong to | Yes, same as an @mention | Yes | Yes |
| Keyword you chose in preferences | Yes, same as an @mention | Yes | Yes |
| Invitation to a channel or workspace | Yes | No | No |
| Incoming call (Buzz) | Yes, as a call, always ringing | No | No |

Slack's defaults are: channels notify on mentions only, and direct messages notify on every message.

### 2. Never notify

- **Your own messages**, whichever device sent them.
- **The conversation on screen.** If the conversation is open in the focused window, no banner. This is the "chat you're currently participating in" case. An open conversation in an unfocused or minimised window still notifies.
  - The thread panel counts. If the thread is open on screen, replies in it don't notify, even when the channel behind it is a different one.
  - Another conversation on screen doesn't stop the banner. A mention in channel A notifies while you're reading channel B.
- **Edits.** An edit that adds your name doesn't notify. Slack doesn't either.
- **Reactions.** Emoji reactions to your messages don't notify. They show in Activity.
- **Deleted messages.** A banner already shown for a message that is then deleted should be withdrawn.
- **Pins, channel topic changes, joins and leaves.** These are system events.
- **Messages from a bot or integration in a channel**, unless they mention you.

### 3. Your settings, in the order they are checked

1. **Do Not Disturb / Pause notifications** (status, or the DND timer). No banner and no push for anything, until it ends.
   - Slack lets a DM sender choose "Notify anyway". Zedu should offer the same.
   - Calls still ring. A missed call shows afterwards.
2. **Muted person.** Nothing from them notifies. Their messages are still delivered and counted.
3. **Quiet hours** (the daily schedule). The same as DND for that time window, in the user's time zone.
4. **"Notify me about"** for the workspace:
   - *All new messages*: every message in every channel notifies.
   - *Direct messages, mentions and keywords* (the default): DMs, @mentions, @channel/@everyone, @here while active, threads you're in, and keywords.
   - *Nothing*: no banners and no pushes. Badges still count.
5. **Per-channel override.** A channel can choose *All*, *Mentions* or *Nothing*, and can be muted.
   - A **muted channel** never notifies, even for an @mention. Its mentions still show a badge (Slack shows the mention count on a muted channel). The channel isn't shown in bold.
   - The channel's choice wins over the workspace's choice.
6. **Per-thread follow.** You can unfollow a thread (no more reply notifications) or follow one you haven't posted in.

### 4. Throttling and grouping

- Several messages from the same person within a few seconds give one banner, not one per message. The banner should be updated with the latest text and a count ("3 new messages"), not dropped.
- A mention or DM must never be lost to grouping. If messages are grouped, a message that would notify on its own is shown in the group's banner.
- Messages can arrive out of order (zedu-be publishes them from separate goroutines). Grouping must not depend on order.

### 5. Desktop and mobile

- When the desktop app is active, mobile pushes wait. Slack sends the push only once the desktop has been idle for a while (a few minutes, or right away after the screen locks), and only if the message is still unread.
- Reading a message on any device clears its banner, push and badge on all the others.
- Settings can differ by device: mobile can choose differently from the desktop.

### 6. More than one workspace

- Notifications from every workspace you belong to arrive, not only the selected one.
- The banner names the workspace when it isn't the selected one. Clicking it switches to that workspace and opens the conversation.
- The other workspaces show a dot or count in the workspace switcher.

### 7. What a banner says

- Title: the sender's name, and the channel (`#general`) for a channel message.
- Body: the message text without formatting, cut at about 100 characters. Files show as "sent a file", voice notes as "sent a voice note".
- Clicking it opens the message, or the thread for a reply.
- The preferences can hide message text ("show sender only"), for privacy on shared screens.

## Sources

Slack help centre, read in December 2026:

- Configure your Slack notifications: <https://slack.com/help/articles/201355156>
- Notify a channel or workspace (@channel, @here): <https://slack.com/help/articles/202009646>
- Mute channels and direct messages: <https://slack.com/help/articles/204411433>
- Pause notifications with Do Not Disturb: <https://slack.com/help/articles/214908388>
- Threads: <https://slack.com/help/articles/115000769927>
- When mobile notifications are sent: <https://slack.com/help/articles/360025446073>

Where Slack's help doesn't say, the rule above is our choice: deleted messages withdrawing a banner, and grouping rather than dropping.

## Where Zedu falls short today

Found while building `test/e2e/notifications.ps1` against the local stack. The suite reports each one as a SKIP with the gap's description, so the skips disappear as the gaps are fixed.

### Desktop

| Gap | Rule | Effect |
|---|---|---|
| The per-channel level (*Mentions* / *Channels*) is saved but not used by the desktop | 5 | Only mute is enforced on the desktop. |
| No @here handling | 1 | @here is treated as @channel. |
| No way to withdraw a banner | 2 | A deleted message's banner stays. |
| DND has no "notify anyway" | 3 | An urgent DM can't get through. |
| The open-DM check doesn't look at the sidebar's current view | 2 | A DM can be marked as on screen when it isn't. |
| Every DM is polled every 10 seconds as a fallback | — | Wasted requests while realtime works. |
| A grouped banner shows the latest message and a count, but doesn't replace the banner already on screen | 4 | Two banners from one sender can be on screen together, a few seconds apart. |
| Clicking a thread-reply banner opens the channel, not the thread | 7 | One more click to reach the reply. |
| Group chats are created on this device only (`group_dm_provider` is a mock) | 1 | No one else is in the chat, so a group message can't notify anyone. |
| DMs have no thread replies | 1 | A reply in a DM thread can't be sent. |
| The app can't accept a workspace invite | 6 | An invited user has to accept on the web before the desktop can see the workspace. |

### Backend (zedu-be)

| Gap | Rule | Effect |
|---|---|---|
| A plain channel message publishes no `new_message` | 3 | *All new messages* can never notify for channels. Only the unread badge updates. |
| @mention notifications are filtered with the *all messages* rule | 3 | With *Mentions* chosen (the default users expect), channel @mentions and @channel never reach the desktop. |
| The user-level `notification_preferences` table is never read | 3 | Settings saved there have no effect. |
| DM reply notifications are queued with the DM channel id as a user id | 1 | Some DM pushes go nowhere. |
| DMs can't be muted on the server | 3 | Muting a person is per device only. |
| Preferences aren't per device | 5 | Mobile and desktop can't differ. |
| No presence check before pushes | 5 | Mobile pushes fire while the user is active on the desktop. |
| "Pause notifications" has no end time | 3 | A pause lasts until it is turned off by hand. |
| Calls ignore preferences | 3 | Ringing through DND is intended; check that missed-call pushes respect it. |
| Feed rows are written only after a successful FCM send | 7 | Without FCM (local stack, desktop-only users) the in-app feed stays empty. |
| Edits, reactions and pins never notify | 2 | Matches the rules. No change needed. |
| `ProcessMentions` builds SQL with string formatting | — | SQL injection risk. Use bound parameters. |
| `buzz_invitation_received` and `file_shared` have an empty `notification_type` | 1 | Clients can't tell what they are. |

## Testing

- Unit: `test/unit/features/dms/domain/notification_decision_test.dart` covers every reason in `NotificationReason`.
- CLI end-to-end: `test/e2e/notifications.ps1`. It needs the local stack (`D:\Code\zedu\zedu-stack`, see its README) with two accounts in `test-accounts.env`. It creates a fresh workspace, has Bob send messages through the API, and watches with `zedu.exe --cli --api http://localhost:8080/api/v1/ --notify-watch` what the desktop would do with each event.
- CLI end-to-end, between accounts: `test/e2e/notifications_multi.ps1`. It starts several `zedu.exe --cli --shell` processes signed in as different accounts, sends every message through the CLI, and reports which banners each shell actually showed.
- To see the decision for a live account: `zedu.exe --cli --notify-watch --seconds 60 [--open <channel id>] [--focused] [--raw]`.
