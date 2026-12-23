# Repeating reminders

**Why:** an alarm app that cannot do "every weekday at 7" gets replaced by the phone's clock.

**Goals:** daily, weekdays, chosen days of the week, monthly, yearly; an optional end date. For tasks,
alarms and events; on the phone, on the web and through any connected AI. Rings offline.

**Not included:** "every 2 weeks", "the first Monday", changing or skipping a single event of a
series, streaks. An AI that asks for one of these is told it is not supported.

**How it behaves**
- It stays one item. **Done** (or **Stop** on an alarm) finishes this time and moves it to the next.
- Ignored: it rings again next time. Lists show only the current one, never a pile of missed ones.
- Finishing a missed one does not silence a later one the same day.
- Snooze moves only this time, not the series.
- "Done today" still shows it, and unticking brings it back.
- Editing changes every coming time. Deleting asks first, because it removes the whole series.
- The 31st means the last day in shorter months; 29 February becomes the 28th.
- The time on the clock stays the same when summer time starts or ends.

**What people see:** a "Repeat" row under the time (Never, Every day, Weekdays, Every week on…, Every
month, Every year, and Ends). Items carry a repeat icon and words such as "Weekdays". The calendar
shows every coming time.

**How it works**
- A `repeat` text column on tasks and events, holding a small part of the calendar standard, such as
  `FREQ=WEEKLY;BYDAY=MO,TU`. Also `snoozed_until`, and `last_done` for tasks.
- One rule, "the next time after X", exists in TypeScript on the server, which gives the web ready
  dates, and in Dart for the phone. Both are tested against the same file of examples.
- Finishing names the day it is for, so sending it twice from an offline phone moves it only once.
- The phone sets up to 14 coming times per item, within its limit of 200 alarms, and tops them up
  every 15 minutes, also when the server is off.
- An older app keeps working: it shows and rings the current time only.
- AI tools get a `repeat` choice; lists tell the AI when it is next due.

**Approaches considered:** one item with a rule (chosen); many copies made ahead (fills the lists,
every edit touches all of them, stops if the server is off for long).
