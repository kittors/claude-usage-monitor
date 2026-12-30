# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.9.1] - 2026-12-31

### Fixed

- Picking today as the billing day no longer says the subscription ends today. The new period started only at the weekly reset time, so if you subscribed earlier in the day, the app still counted the last day of the previous period and sent a reminder. Picking today now starts the period today, for both the days left and this month's spend. The list marks today, and Settings shows the days left right below. If you renew on the same day of the month, pick today again.
- While Claude Code is busy, the app uses less than half the CPU it did. Every few seconds it walked the whole session folder to find what changed; now it reads only the files macOS reports as changed, and walks the folder about once a minute as a safety net, or when a session is new or gone. The panel also kept playing its number animations while closed, and no longer does.

## [1.9.0] - 2026-12-31

### Added

- Limits show how you got here and where you're heading. Each limit is a trend whose color follows how close it was to the safe line at that moment: green, amber near the line, orange past it. The dashed line is the safe line, which rises over the week or the 5 hours. From now on, dots continue at your recent pace, the last 24 hours for the week and the last hour for the 5 hours, and end either where the limit would run out, with the time, or at the reset, with about how much you'd have used. The trend passes through every official reading; between two readings it follows what this Mac spent, and tooltips mark those values with "~". If Claude resets the weekly limit mid-week, the chart starts from there. Click another limit to enlarge it.

### Changed

- The menu bar icon is easier to read. It stays black or white like the rest of the menu bar while there is room to spare, on any wallpaper, and takes on color only when a limit needs attention, with darker shades on a light menu bar.
- Colors follow the safe line instead of the percentage alone: green with room to spare, amber close to the line or past 80%, orange past the line or 90%, and red from 95%. 26% on day 5 of the week is fine; 26% on day 1 is not.
- The exit shield appears only when the exit is not safe, with an exclamation mark. Nothing shows while the exit is safe or being checked again.
- Output speed is simpler. The last hour is a waveform: a bar for each minute, longer with more requests running in parallel and brighter when output is faster.
- Spend is simpler. Under the amount are today, tokens, and the cache hit rate. The token mix, savings, and exact period are in their tooltips, and the per-model list appears only when more than one model matters.
- Tooltips are redesigned. An arrow points at what they describe, the key number leads, values line up in columns, tokens get a bar split by cost, and in charts the tooltip follows the pointer.

## [1.8.0] - 2026-12-22

### Added

- Parallel requests in Output speed. The Detailed layout now shows how many requests were waiting for a reply at the same moment: the most in the last minute as a number, and a bar for each minute of the last hour under the speed chart, on the same time axis. It counts every model, session and subagent together, includes requests that failed and were retried, and leaves out the time tools are running. Point at a bar for that minute's parallel requests, replies and tokens, or at the number for what is running now and when the hour peaked. In the Simple layout these numbers are in the tooltip.

### Changed

- The Detailed layout of Output speed is tidier. The last hour's average and reply count moved to the tooltip of the speed, replies from other models stay on the chart as faint dots, and the right end of the line marks the current average.
- After 5 minutes without a reply, the speed in the panel no longer turns into a dash. It stays at the average as of the last reply, dimmed, with how long ago that was, such as "12 min ago".

### Fixed

- Output speed follows the model you're using. After you switched models, the panel stayed on the old one until its last reply was more than an hour old, so it showed a dash and nothing in progress while the new model was busy replying. It now shows the model with the most output in the last 5 minutes and moves to another once that one has at least twice as much, so two models in similar use don't keep trading places. Clicking the model name still shows the others until the panel closes. The menu bar value follows the same model.
- "Generating" counts requests from every model and session, not only the model on show. A session copied while it was waiting for a reply no longer looks busy in both copies, and replies that take longer than 10 minutes keep showing for up to 15.

## [1.7.4] - 2026-11-13

### Fixed

- The app now follows Claude Code when you sign in to another account. Before, the panel kept the old account's plan, subscription status and days left while the limits moved to the new account: Claude Code revokes the old login when it switches, and the app picked up the new one for the limits but read the account profile only every 6 hours. The app now reads which account Claude Code is signed in to every 30 seconds and at launch, without sending a request. When that changes, it shows the new account right away, with any numbers Claude Code has already checked for it, and checks once to confirm. Any check that finds a different login also reads the account profile, and signing out of Claude Code brings up the sign-in prompt right away. Point at the plan badge to see which account the panel shows.
- Each account keeps its own billing day and weekly figures. The billing day in Settings > Usage belongs to the account you're signed in to, and switching back restores it. An account the app hasn't seen before shows no days left until you pick its billing day. The plan, the weekly reset time, the ratio behind the estimate and any mid-week reset are kept per account too, and so is the pace of official usage checks, so a rate limit on one account no longer holds up checks for another. Reminders about a subscription problem are tracked per account as well.
- The week's estimate stays right when you switch accounts partway through a week. Spending on this Mac isn't tied to an account, so the old account's spending counted against the new account's allowance and could make it look several times larger. The app now notes when you switch and leaves spending on other accounts out of this account's allowance, including when you switch back and forth. Point at the week's amount to see how the estimate adds up, and at the line below it for what was spent on other accounts.

## [1.7.3] - 2026-11-11

### Fixed

- The week's estimate and what's left are right again after Claude resets the weekly limit partway through a week. The official percentage starts again from 0 while this Mac's spending for the week keeps adding up, so once the percentage passed 10% the app worked out an allowance about ten times too large, and would have borrowed it at the start of the next week. When a reading comes back 5 points or more below an earlier one from the same week, the app now treats it as a reset and works out when it happened from the readings on either side. Only spending after the reset counts against the limit, and the week's estimate is what was spent before it plus a full allowance after it. Point at the week's amount to see how the estimate adds up, and at the line below it for when the reset happened.
- A ratio borrowed from an earlier week is no longer used when it can't match this week's own reading, for example after a plan change, or one worked out before the app could recognize a reset. The app uses this week's reading instead.

## [1.7.2] - 2026-11-11

### Fixed

- Official usage no longer gets stuck on "Too many requests" during long Claude Code sessions. Claude's usage endpoint shares one small allowance across every client on your account, including Claude Code's own /usage, and refills it slowly. The old pace of up to one check every 5 minutes could use it up after several hours of heavy use, and the app then sat out 429s for most of an hour. The app now checks at most once every 20 minutes on average, with a few in a row after a quiet spell and one always kept for Refresh. If Claude still rate limits it, it waits 15 minutes before asking again, doubling up to an hour while that continues, then checks at half the pace or slower and returns to the usual pace over the next several hours. The wait carries over when the app restarts.
- The limits no longer sit on old numbers while Claude Code has newer ones. Claude Code saves the last official usage it read in its settings file, and the app now picks up newer numbers for the same account from there without sending a request, including while it waits out a rate limit. When Claude Code checked within the last minute, the app uses those numbers instead of checking again. Point at the sync status to see when the numbers came from Claude Code.
- The status now says "Rate limited by Claude" with the time until the next automatic check, instead of "Too many requests", and its tooltip explains that the allowance is shared with Claude Code.

## [1.7.1] - 2026-11-10

### Fixed

- The plan badge no longer says the subscription has ended while your account profile still shows a paid plan, even if its subscription status reads canceled. As in Claude Code, the subscription counts as active while the profile shows a paid plan. It shows as ended only when the plan is gone and the status says it has ended too, and a plan the app doesn't recognize, with no status, no longer counts as ended.

## [1.7.0] - 2026-11-05

### Added

- The panel shows your plan as a badge beside the title, PRO outlined, MAX tinted and ULTRA solid in Claude's clay, followed by the days left in your subscription period, such as "23 days left". The days turn amber in the last 3 days. A Claude Code login can't read the renewal date, so the period follows your billing day in Settings > Usage, on the same clock as the billing month, and nothing is shown until you pick a billing day. Point at the badge for the end date, the subscription status and when the login expires.
- The subscription status now comes from your official account profile, read along with the plan: every 6 hours, and every hour near the billing day or right after a new period starts. A failed renewal payment, a payment that needs confirming, or an ended subscription shows in red beside the badge.
- Expiry reminders: a notification 3 days and 1 day before the billing day, when the subscription status shows a problem, and 1 day before the Claude Code login expires. Turn them off in Settings > Menu Bar > Expiry reminders. Settings > Panel > Subscription can show the days left only when something needs attention.
- When notifications for the app are off in System Settings, Settings > Menu Bar says the alerts won't appear and opens the right page.

## [1.6.6] - 2026-10-31

### Changed

- The panel and Settings > Usage now show Pro, Max and Ultra: Max 5x is now Max, and Max 20x is now Ultra. A 5-hour limit is shown only when the official usage response includes it, so accounts without one keep their weekly limits without an idle 0% session row.

## [1.6.5] - 2026-10-25

### Fixed

- The output speed line no longer breaks into pieces when a few minutes pass without a reply, and no longer drops to the bottom when only one slow reply is left in the window. It now takes a point each time a reply finishes, at that moment's 5-minute average, and joins the points with a smooth curve that never swings past them. The right end is still the current 5-minute average, the number above the chart. Pointing at the simple line snaps to the nearest reply.

## [1.6.4] - 2026-10-25

### Changed

- Tooltips in the panel show after a short pause instead of the system's second or two, and moving from one item to the next switches them straight away. The panel draws them in its own style; the system tooltips it used before often did not show at all while the app was in the background.
- Simple layouts keep their details in tooltips. A limit shows its full name, when it resets, the time left, and where the safe line is with how much is left or how far over you are. Output speed shows the replies, tokens and time behind the number, plus the last hour. The spend amount lists tokens, requests, today, the cache hit rate and each model.
- Folded sections show their details on hover too: when each limit resets, the last 5 minutes and the last hour, or the period's day, estimate, what is left and today. The folded process list shows each process and its memory.
- Pointing at the line under the spend amount shows the estimate, what is spent and what is left, with how the full-week amount was worked out. Pointing at a token type says how it is billed, Other lists the models it groups, each model shows its requests and tokens, and the footer buttons show their shortcuts.

### Fixed

- What is left under the spend amount is the estimate as shown minus what is spent, so the numbers add up. It used the unrounded estimate and could be a dollar off.

## [1.6.3] - 2026-10-25

### Fixed

- Output speed in Settings › Menu Bar moves with the clock, as it does in the panel. While the window is on screen, the speed value and the menu bar preview are worked out again every second, so they no longer wait for the next reply while older replies slide out of the last 5 minutes, which left them a few tokens per second behind the panel. The menu bar itself now checks every second instead of every 5 seconds, so all three show the same number.
- With no replies in the last 5 minutes, the speed value in Settings › Menu Bar shows "–" like the menu bar, instead of a sample 64.

## [1.6.2] - 2026-10-25

### Added

- Limits, Output speed and Spend fold away. Click a section's title to collapse it to one line with a summary beside the title, such as "5-hour 4%  Week 7%  Fable 0%", "84 tok/s" or "Week $257.88", and click again to bring it back. The panel remembers which sections are folded. Pointing at a title shows the arrow. When new official numbers cannot be fetched, folded limits leave the percentages uncolored and say why, such as "Login expired", so old numbers don't read as current.
- A Panel tab in Settings chooses what the panel shows. Limits, Output speed and Spend can each be Detailed, Simple or Hidden; the exit row can show always or only when something is wrong; and the process list can be turned off. Changes apply as you make them, so the panel can show nothing but the limits.
- Simple layouts. Limits put each limit on one line with its name, bar and percentage, and the reset time moves to the tooltip. Output speed shows the last 5 minutes and the hour's line. Spend keeps the amount, the estimate and the last 14 days.

### Changed

- Empty sections say what they are waiting for in a short note instead of drawing empty charts and dashes. With no replies in the last hour, Output speed no longer draws an empty chart with a lone 100 tok/s line. Limits without official numbers explain why and offer the sign-in button when one is needed, and This week before the weekly limit has synced says so instead of leaving a blank space under the tabs.
- Pointing at a limit bar shows the safe line in the line under the bar, in place of the reset time. The floating label it replaces covered the title of the row above.
- Limits no longer wait for the local index, so they show during the first scan and when no Claude Code sessions are found.
- The dates of the spend period sit on the section's title line, which saves a line.
- Settings › Display is now Settings › Menu Bar. The reset time format, the countdown and the currency moved to the Panel tab, where Output speed's "Every reply" is now Detailed.

## [1.6.1] - 2026-10-25

### Added

- Output speed. A new section in the panel shows how fast replies come in, in tokens per second over the last 5 minutes, with a line of how that moved over the last hour. While a request is waiting for its reply, the section title says how long it has been generating. A reply's speed is its output tokens, thinking included, divided by the time from sending the request to the end of the reply, so it includes the queue and the wait for the first token. Replies are averaged by tokens, so sessions running side by side don't add up and short replies barely move it. Speeds are kept per model: the panel follows the model with the most output in the last hour, and when more than one was used, clicking the model name switches. It needs Claude Code 2.1.304 or later, which records when each request is sent.
- Settings › Display › Output speed can plot every reply in the last hour instead of the line, or hide the section.
- Output speed (TOK/S) can be added to the menu bar values. It is off by default.

### Changed

- The projection next to the amount in Spend is now what this Mac spends with the weekly limit fully used, however fast the week goes: this week's spend at the last sync divided by the official weekly percentage. Early in a week it had counted the first hours as a whole day and multiplied by seven, so two hours that cost $35 projected $245. This month adds every remaining week used in full, and Today still projects at today's pace. The line under the amount shows what is left, such as "Day 1 of 7 · $2,792 left", so the two numbers add up.
- While this week's percentage is under 10%, the projection borrows the last ratio taken at 10% or more, or uses this week's own reading until there is one, because a small whole-number percentage is rough. Extra usage no longer changes the projection.

## [1.6.0] - 2026-10-25 [YANKED]

Tagged but never published: its tests did not build with the Swift 6.1 that makes releases. Everything in it ships in 1.6.1.

## [1.5.0] - 2026-10-20

### Added

- When the current pace would use up the weekly limit before the period ends, the line under the amount in Spend says when, such as "Day 3 of 7 · $716/day · runs out Thu". Point at the amount for the time and the numbers behind it.
- Claude Haiku 5.5 is priced at the published $0.10 per million input tokens and $0.50 per million output tokens. A request whose prompt is over 100,000 tokens, counting cache writes and reads, pays the higher rate of $0.50 input and $2.50 output on all of its tokens.

### Fixed

- The projection next to the amount in Spend stops at the weekly limit. It was the daily average times the days in the period, so a fast week could project $5,012 when the limit runs out at about $3,200. The limit is now converted into spend on this Mac at the last sync: this week's spend at that moment divided by the official weekly percentage, for example $2,011 at 63%, which runs out at about $3,193. At the current pace the projection stops there until the weekly reset, and This month and Today stop at each week's limit the same way. Nothing is capped when extra usage pays past the limit, or while the weekly percentage is under 10%, where one point is too coarse to go on.
- Claude Sonnet 5.5 has its own prices. It had been priced as Sonnet 5, which overstated cache reads at $0.20 per million tokens instead of $0.10.

## [1.4.1] - 2026-10-06

### Fixed

- Switching between This month, This week and Today no longer drops frames. All three periods are laid out ahead of time and their numbers cross-fade in place, so a switch no longer measures and redraws every number. On the main thread, the first frame after a click went from about 36 ms to about 9 ms, and a whole switch from about 280 ms to about 105 ms.
- A long amount next to its projection, such as a yen or won total, could be wider than the panel and push everything to the left. The amount and the projection now shrink together to fit on one line.
- Opening or closing the process list while numbers are updating no longer makes the content below it jump.
- The limit rows no longer build new date formatters every second, which removes a small stutter that could land in the middle of an animation.

### Changed

- In Spend, labels keep their place across periods instead of shifting with the width of each number. Numbers still roll when new usage arrives or the currency changes.
- The tooltip on the amount explains the projection and how to change the currency.

## [1.4.0] - 2026-10-05

### Added

- The 5-hour and weekly bars show a safe line: how much can be used by now and still last until the reset. The 5-hour line follows the time that has passed. The weekly line counts the week in days from the weekly reset and allows one seventh more each day. Usage past the line turns red, except in the first half hour of a 5-hour window.
- Point at a bar to see the safe line's percentage and how much is left before it, or how far past it you are.
- Spend shows a projected total for the period at the current pace, next to the amount.

### Changed

- The daily average counts the time that has passed instead of whole days, so the average times the days in the period equals the projected total.
- Model shares add up to exactly 100% and model amounts add up to the period total, with one precision throughout: 99.8% and 0.2% instead of 100% and 0.2%.
- Switching between This month, This week and Today slides the selection and rolls every number in one motion, and the chart brightens the days in the selected period.
- The system tooltip with the reset time moved to the title and reset lines of each limit, so it no longer appears on top of the safe line label.

## [1.3.0] - 2026-10-05

### Added

- Clawd carries the exit shield in the menu bar, drawn in its own pixel style and color: a cut-out check when the exit is safe, red with an exclamation mark when it is not, three dots while a safe exit is checked again, and all red for a direct IPv6 connection.
- Clawd keeps moving: it blinks, looks around, hops, walks in, peeks out of the ground, and turns around, with the 15 moves from the Claude Code welcome screen. It hops when new usage arrives and does a move when you click it. On a risky exit it only looks around and hides. It stays still with Reduce Motion, while the display sleeps, and when the menu bar is hidden. **Settings > Display > Clawd animation** turns the moves off.

### Changed

- Clawd follows the new design in Claude Code 2.1.285, in the menu bar, the panel, and the app icon.

## [1.2.6] - 2026-10-04

### Changed

- Automatic checks ask only when the numbers can have moved. The official percentages are whole numbers, so the app works out from the current window how much local usage moves one by a point, and checks once that much has been used, or about a third of it when Claude Code pauses between turns. Replaying a heavy morning, this sent 25 requests in two hours instead of 126, and new numbers showed up about a minute and a half after they changed.
- Requests to the usage endpoint share a budget that survives restarts: about one every 5 minutes on average, a few in a row after a quiet spell, and one always kept for **Refresh**. Every Claude client on the account draws on the same allowance, and a refusal comes without a wait time, so staying well under it is what keeps checks from being rate-limited. If a 429 still arrives, the budget empties before checks back off.
- **Settings > Usage > Interval** sets the shortest gap between automatic checks, 30 seconds by default and anything from 10 seconds to 1 hour. The fixed frequencies under **Check automatically** are gone. A frequency chosen before carries over as the interval.
- Opening the panel checks only when usage since the last sync may have moved the numbers.
- The menu bar shield stays still during the exit check before each request. It turns red and spins only when the network changes and a safe exit is checked again.
- An exit check takes about 0.7 seconds instead of more than 4. Without an IPv6 route, the IPv6 probe now ends at once instead of waiting out its timeout, so every sync finishes sooner.

### Fixed

- A limit drops to 0% the moment it resets, in the panel and the menu bar, without waiting for a check. Before, the panel kept the last period's percentage beside "Reset" until the next sync came back. This week's cost switches to the new week at the same moment.
- While the exit is checked again in the background, a failed exit no longer shows a safe shield before the result arrives.

## [1.2.5] - 2026-10-01

### Changed

- While an update downloads, **Settings > General > App update** shows the percentage only beside the progress bar. The line above names the version being downloaded instead of repeating the percentage.
- The exit in the panel is checked again when the route, a network interface, or the system proxy changes. A virtual adapter that does not replace the default route is included. Nothing is polled while the network stays the same. If the new check cannot confirm an exit, the previous address is cleared.
- While a safe exit is checked again, the menu bar shield turns red and a short arc spins inside it. A risky exit keeps the warning shield until the result arrives. Becoming safe does not show the spinner.

## [1.2.4] - 2026-09-29

### Added

- **Settings > Display > Reset times** can show each reset as a full date, such as Oct 3, 2026 22:00, instead of Sat 22:00, in the system time zone. A countdown to the second can sit beside it and ticks every second. Hovering a reset shows the full date and the time zone.

### Changed

- Opening the panel checks official usage only when tokens were used since the last sync. With no new usage the numbers cannot change, so it shows the last ones without sending a request. Refresh still checks every time.
- Automatic checks follow the same rule at every interval, including the checks at launch, after wake, and at a window reset. Settings > Usage explains this under each option.

### Fixed

- A pinned interface language now stays after the app restarts. Before, it fell back to the system language on the next launch.

## [1.2.3] - 2026-09-29

### Added

- Opening the menu bar panel checks official usage right away, on by default. **Settings > Usage > Check when the panel opens** turns it off. Like Refresh, it only needs an allowed exit.
- The menu bar can show several values at once: 5-hour, week (all models), per-model weekly limits such as Fable, and today's, this week's, or this month's cost. Pick them in **Settings > Display > Menu bar values**. The default is 5-hour only. With more than one, each value sits in a narrow column under a small label, so it stays compact and says what it is. Hovering lists the full names.
- When a newer version is out, a small dot appears on **Settings…** in the panel footer. Clicking it opens **Settings > General** with the update row highlighted and the release notes open. **Skip** there hides the dot for that version only. A newer version shows it again, and Settings can still update at any time.

### Changed

- The refresh icon keeps turning until the new numbers arrive. While a check is in flight, the status next to Limits reads Syncing.
- New numbers roll into place and bars ease to their new length. When a limit rises, the increase shows beside it for a few seconds.
- Release notes in Settings are rendered as formatted Markdown: headings, nested lists, inline code, and code blocks. The notes fade out at the top and bottom edges when there is more to scroll.

## [1.2.2] - 2026-09-29

### Added

- **Settings > Usage > Check automatically** sets how often official usage is checked while Claude Code is in use:
  - **By token use** is the default. A check runs when new usage since the last check reaches $0.50 at API prices, at least every 2 minutes while tokens keep being used, and once more 15 seconds after they stop.
  - Fixed intervals of 10 seconds, 30 seconds, 1 minute, 2 minutes, and 5 minutes are also available.
- The panel lists running Claude processes. Each Claude Code session gets its own row with its working directory and memory, and hovering shows Force Quit. Claude Code in Terminal is recognized however it was installed: the install script, Homebrew, npm, or the copy inside the desktop app. Helper processes of the desktop app are counted under Claude.

### Changed

- Automatic checks run only while Claude Code is in use and the exit is allowed. In use means a Claude Code session is running, in Terminal or in the desktop app, and it used tokens in the last 5 minutes. Refresh only needs an allowed exit.
- Any two official requests are at least 10 seconds apart, down from a minute. Refresh says why when it does not send a request: it just checked, the rate limit is active, or the exit is not allowed.
- Renew login automatically is on by default again. Existing installs have it turned back on once. After that, your choice is kept.
- The app reads the login before it checks the exit, so it makes no network requests while signed out.
- Official requests always use IPv4. The panel no longer has a button to block IPv6. A direct IPv6 connection from mainland China, Hong Kong, or Macau shows a severe warning in the panel and the menu bar.
- Expanding and collapsing the process list moves the whole panel in one smooth animation. Content below no longer jumps ahead of the list or overlaps it. Pressing the row no longer dims it.
- While the exit is being checked, the panel shows placeholders in the same layout as the result, then fades the result in.
- The hidden part of the exit address is replaced digit for digit with dots, so showing the full address changes only the digits.

## [1.2.1] - 2026-09-29

### Changed

- The Claude exit address keeps a fixed width. Showing the full IP no longer shifts the row.
- Settings > General > App update opens the notes for that version. A download shows a progress bar and a percentage, in Settings and in the menu bar panel.

## [1.2.0] - 2026-09-29

### Added

- The interface follows the system language. Simplified Chinese is used when the system language is Chinese. Otherwise it is English. Settings can pin either language.
- Amounts can be shown in USD, CNY, JPY, GBP, EUR, HKD, SGD, AUD, CAD, CHF, or KRW. Rates are fetched from Frankfurter about once an hour and apply to the panel, the menu bar, and Settings.
- The app can install a newer GitHub release after checking the zip against its SHA-256 file.
- Settings can set a proxy for official usage and login renewal. Leave it empty to use the system proxy.
- The panel shows the Claude exit: the address `api.anthropic.com` sees, with the country. The address is shortened until the pointer is over it.
- A shield beside the menu bar value shows whether that exit is outside mainland China, Hong Kong, and Macau. It is on by default. Settings > Display can turn it off.
- Usage color follows how full the limit is: green, yellow-green, amber, orange, then red.

### Changed

- Official usage is requested while Claude Code is in use, at least a minute apart. Opening the panel, Refresh, and a known window reset also fetch, with that same spacing. While Claude Code is idle, the app does not call `api.anthropic.com`.
- Before each official usage request, the app checks the Claude exit. If the check fails, or the exit is in mainland China, Hong Kong, or Macau, the request is not sent.
- IPv6 stays available. The panel notes that it is still a risk, and has a button to keep this app's official requests on IPv4. If an IPv6 connection to Claude is direct from mainland China, Hong Kong, or Macau, the panel and the shield show a severe warning. That warning does not stop the usage request.
- Automatic login renewal is off by default. This version turns it off once, even if it was on before. You can turn it back on. Renewal uses the same proxy as usage.
- Requests to Anthropic no longer use a `claude-usage-monitor` user agent.

### Removed

- The manual exchange-rate field.

## [1.1.0] - 2026-09-29

### Added

- **Automatic login renewal** (on by default, Settings > Usage). Claude Code's access token expires after about 8 hours, and only the CLI renews it. The app renews it about 5 minutes before it expires, the same way Claude Code does:
  - it uses the same lock files, so it does not renew at the same time as Claude Code;
  - it checks that the keychain item can be written, writes, then reads the result back;
  - it replaces only the `claudeAiOauth` tokens and leaves the rest of the item untouched;
  - if Claude Code renewed or signed in during the attempt, the app keeps that result.

  With renewal off, the app does not write to the keychain.
- **Sign-in detection.** When the Claude Code login has expired or was cleared, the panel and Settings say so and offer Sign in with Claude Code in Terminal. That runs `claude auth login`. After you finish in the browser, the app picks up the new login.
- Settings shows when the Claude Code login expires.

### Changed

- **Official numbers only.** 5-hour and weekly percentages come from the official usage endpoint and are shown like Claude Code `/usage` (rounded down). Local estimates are gone: no extrapolation between syncs, no local-cost budgets, no inferred mid-cycle weekly reset. If the endpoint is unavailable, the app keeps the last official values and shows when they were fetched. If it has never synced, it shows the reason and leaves the percentages blank.
- The panel syncs when opened if the data is older than a minute, and again when a window resets.
- Credentials are read the way Claude Code reads them, through `/usr/bin/security`. Claude Code clears other apps' keychain access each time it rewrites the item, so the Keychain API asked for a password after every token refresh.
- **Spend follows the weekly quota.** The default window is the official weekly reset, to the second, and usage before that instant stays in the previous week. Tabs on the section switch to the billing month or to today. The month uses your billing day and the same clock. Each range ends on the last second of the window.
- The warning slider tracks the pointer in 1% steps.

### Removed

- The Plan settings page (budgets and the weekly start override). The plan comes from the account profile.

## [1.0.0] - 2026-09-29

The first public release: a minimal macOS menu bar app that shows your Claude / Claude Code usage at a glance.

### Features

- **Official limits** – 5-hour, weekly (all models) and per-model weekly (e.g. Fable) utilization with reset times, from the same endpoint Claude Code's `/usage` uses.
- **Live between syncs** – the official endpoint is polled every 5 minutes with exponential backoff on rate limits; in between, percentages are extrapolated from local usage and corrected on the next sync.
- **Mid-cycle weekly resets** – when the weekly quota is reset early (while the regular reset time stays the same), local cost is counted from the reset instead of the start of the cycle. The reset is detected from a drop in the official percentage, inferred by fitting local cost against the official percentages if the app was not running at the time, or can be set manually.
- **Billing cycle** – API-equivalent cost, requests, total tokens, input / output / cache write / cache read breakdown, cache hit rate and savings, cost per model and a 14-day trend, anchored to your billing day.
- **Accurate local accounting** – incremental parsing of `~/.claude/projects/**/*.jsonl` including sub-agent logs, de-duplicated by message and request ID (keeping the final output count), priced at official API rates (5-minute and 1-hour cache writes, per-model cache reads, fast mode).
- **Menu bar** – Clawd or the Claude logo with a percentage, a ring or dual bars; turns amber past your warning threshold and red near the limit.
- **Notifications** – when 5-hour or weekly usage crosses your warning threshold, and again at 95%.
- **Settings** – plan, billing day, data directory, currency (USD or CNY with a custom rate), menu bar style, warning threshold and launch at login.
- **Fast** – the first scan of about 5 GB of logs takes around 5 seconds; after that a compact binary index loads in about 20 ms and incremental updates driven by FSEvents take about 40 ms.

### Privacy

- Claude Code's credentials are read from the keychain, kept in memory only and sent only to `api.anthropic.com`. They are never written to disk, logged, refreshed or modified, so Claude Code's own sign-in is never affected.
- Session logs are read locally and never uploaded.

### Notes

- The app UI is in Simplified Chinese.
- Local cost only covers Claude Code on this Mac. Usage from claude.ai, the mobile apps or other computers shows up in the official percentages only.
- If Claude Code's credentials have expired, the app falls back to local estimates until Claude Code (the CLI) refreshes them.
