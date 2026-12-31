import '../screens/calendar_screen.dart';
import '../screens/settings/island_studio.dart';

import 'package:flutter/material.dart';

import '../screens/reviews/reviews_screen.dart';
import '../screens/budgets/money_plan_screen.dart';
import '../screens/schedules_screen.dart';
import '../screens/journeys/road_comparison_screen.dart';
import '../screens/commutes/commutes_screen.dart';

import 'package:daily_companion/content/trip_shared_notes.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/settings/category_management_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';

/// One chapter of the in-app manual.
class ManualSection {
  const ManualSection({
    required this.title,
    required this.icon,
    required this.summary,
    required this.paragraphs,
    this.group = 'More',
    this.screen,
    this.missionId,
  });

  final String title;
  final IconData icon;

  /// One line under the title while the chapter is closed: what the chapter
  /// is for, in the reader's words. The full body opens on a tap.
  final String summary;
  final List<String> paragraphs;

  /// The group the chapter is filed under. The guide reads in four groups —
  /// Start here, Transactions, Trips and packing, Places and tools — rather than one
  /// flat list of fifteen cards. Tools is the catch-all: the map, reminders,
  /// widgets and the data chapters all live there.
  final String group;

  /// The real screen the chapter describes, when one exists — opened by the
  /// chapter's closing action. Chapters whose subject is a flow (a sheet, a
  /// picker) have none: a button that promises a screen and opens a form is a
  /// broken promise.
  final Widget? screen;

  /// The practice mission this chapter can replay, when one exists. Only the
  /// three chapters the tour teaches carry one; "Try it" starts it from the
  /// guide.
  final String? missionId;
}

/// Plain-language instructions for the whole app.
///
/// Written to be read on a phone by someone who wants to finish a task, not to
/// admire the prose. Short sentences, concrete steps, no jargon.
const List<ManualSection> appManual = [
  ManualSection(
    title: 'Quick start',
    group: 'Start here',
    icon: Icons.bolt_rounded,
    summary: 'Log money, start a trip, keep a backup.',
    paragraphs: [
      'Open Transactions and tap +. Choose Money out or Money in, enter the amount, pick a category '
          'and save.',
      'Start a trip with New journey on Trips. Enter where you leave from, '
          'where you go and when you start.',
      'Keep a backup from Settings, Data and backup. The file holds every '
          'record and every photo.',
    ],
  ),
  ManualSection(
    title: 'The basics',
    group: 'Start here',
    icon: Icons.home_rounded,
    summary: 'Where your records live, and what the two balances mean.',
    paragraphs: [
      'Tap the gear to search Settings, browse by topic or open All settings. Open Appearance, then Theme to choose Generic, Fieldbook or an imported palette.',
      'In Appearance → Vibration and volume, drag Intensity to try a tap. On Android, open Android vibration settings and turn on Touch feedback. Return to TBRN Carry and try Test two pulses with Direct pulses on and off.',
      'In the Tutorial section, tap Try the controls to practise with a sample receipt, a repayment and different designs.',
      'The agenda on Overview shows bills, paydays, trip plans, unfinished packing and today’s ledger. Tap a row to act on it.',
      'Choose Daily check-in once you have looked over your day. Days with no spending count too. Check in on 3, 7, 30 or 100 consecutive days to reach a milestone. Missing a full day resets your current streak. Your best run stays saved.',
      'Preview image shows only your check-in totals and milestone. The image leaves out dates, places, money and names.',
      'Your money and trips live on this phone. There is no account and no '
          'sync.',
      'Your all-time balance includes earlier months. This month’s net is income minus expenses for the month on screen. After savings also subtracts what you put away and adds back what you released.',
      'Back up from Settings when you want a copy. The backup holds every '
          'record and every photo.',
    ],
  ),
  ManualSection(
    title: 'Overview islands and celebrations',
    group: 'Start here',
    icon: Icons.landscape_outlined,
    screen: IslandStudio(),
    summary: 'Change the landscape or choose which holidays appear.',
    paragraphs: [
      'Open Settings → Overview islands. Mountains · day and night follows your phone’s clock. Day starts at 6 am and night at 7 pm. Choose Mountains · fixed to keep the sun or moon in the same spot.',
      'Choose Change every day to rotate between six landscapes, including Valley cable cars, Harbour lights and Windmill fields. Pick one landscape to stop rotating.',
      'Turn on Remember scenery by theme to keep a different view with each palette. The At a glance widget uses your chosen landscape.',
      'Expand Celebrations. Uncheck a holiday to hide it. Tap its name to preview the artwork, choose A or B, or alternate each year.',
      'Tap a holiday illustration to replay it. If two scenes overlap, use the arrows beside the date to pick one until midnight or the event ends.',
      'Expand Create your own to copy a design prompt. Import a JSON file to preview the artwork, dates and motion. Turn on Use schedule from file to follow the times in your design. Turn it off to choose dates yourself.',
      'Open Settings → Money and dates → Festival dates to check for Nepali holiday updates. Downloaded dates work offline.',
    ],
  ),
  ManualSection(
    title: 'Calendar and event icons',
    group: 'Start here',
    icon: Icons.calendar_month_outlined,
    screen: CalendarScreen(),
    summary: 'Mark a birthday and recognise paydays and due dates.',
    paragraphs: [
      'Tap the date on Overview. Select a day to see all its events. Use Week for a closer look or Month for the full grid.',
      'Tap the sliders beside the cake to open Event icons. Pick a symbol for each event type. Changes apply immediately. Tap Restore default icons to bring back the cake, banknotes and handshake.',
      'Select a day and tap the cake to mark a birthday. It repeats each year using the calendar you chose, including Nepali dates. Tap the cake again to remove it.',
      'Add a payday or debt under Bills & paydays to mark it on the calendar. Postponing moves the marker. Settling a debt clears its marker and leaves the transaction in the ledger.',
    ],
  ),
  ManualSection(
    title: 'Recording money',
    group: 'Transactions',
    screen: TransactionsScreen(),
    missionId: 'money',
    icon: Icons.receipt_long_rounded,
    summary: 'Add, edit and delete a record.',
    paragraphs: [
      'Tap + at the bottom right of Transactions or Overview. Choose Money out for an expense. Enter the amount, pick a category and save.',
      'The form opens on the category you used last and on Cash. Change the '
          'date when you record something late. The clock chip keeps the time '
          'you choose.',
      'Description is optional. Leave it empty and the category name stands '
          'in for it.',
      'Choose Money in to record income. Tap the month on the receipt in Transactions to filter your records by day.',
      'Tap a row to open it. Edit changes the record. Delete moves it to the '
          'trash, where you can put it back.',
    ],
  ),
  ManualSection(
    title: 'Receipt printer',
    group: 'Transactions',
    icon: Icons.print_outlined,
    screen: TransactionsScreen(),
    summary: 'Control the sound, paper colour and print motion.',
    paragraphs: [
      'Save new spending or income to feed the paper and flash the green light three times. The printer stays quiet when you switch tabs, browse months, open a form or cancel.',
      'After a week without a new entry, the printer starts to show wear. Record today’s spending to make it look new again.',
      'Open Settings → Appearance. Under Receipt style, choose Classic for ivory paper or Match theme for a layout that follows your built-in theme. Imported themes can set the paper colour. Turn off Receipt sound to mute the printer, or use Vibration and volume to adjust it.',
      'The phone’s reduced motion setting keeps the paper still. You can try printing a sample under Tutorial → Try the controls without adding a transaction.',
    ],
  ),
  ManualSection(
    title: 'Cash and online',
    group: 'Transactions',
    icon: Icons.account_balance_wallet_rounded,
    summary: 'Check cash and online payments separately.',
    paragraphs: [
      'Paying online still counts against the same category budget. Changing the payment method moves the amount between Cash and Online without charging the budget twice.',
      'Cash and Online stay separate. The summary hides the split until you '
          'record an online payment.',
      'Older rows with no method stay unspecified. The app never guesses that '
          'they were cash.',
    ],
  ),
  ManualSection(
    title: 'Finding a record',
    group: 'Transactions',
    screen: TransactionsScreen(),
    icon: Icons.search_rounded,
    summary: 'Scan a receipt, find an entry or repeat it.',
    paragraphs: [
      'Search looks across all months. Combine words with dates, currency, amount, category, place or journey. Clear all keeps your search words.',
      'On Android, open a new expense and choose Scan receipt. Take a photo or pick one. Check the suggested total, amount and currency before saving. Scanning reads Latin text on this device.',
      'To repeat an entry, open it and tap Use again. Check the details and save. The draft starts today without the old GPS fix, journey or shared payer.',
      'Swipe left or hold a transaction row for actions.',
      'All, Expenses and Income change the list. They do not change the '
          'summary or the charts.',
    ],
  ),
  ManualSection(
    title: 'Charts',
    group: 'Transactions',
    screen: TransactionsScreen(),
    icon: Icons.donut_large_rounded,
    summary: 'See where the month went and when it changed.',
    paragraphs: [
      'Tap View insights below the balance. The wallet opens Money plan, the shapes open Categories and the piggy bank opens Budgets and savings. Hold an icon to see its name.',
      'To reuse an allocation, open Money plan and choose Payday options → Save preset. Next month, choose a saved preset. Select Top up to targets to count what carried over. If you have Rs. 4,500 left on a Rs. 5,000 target, you’ll add Rs. 500.',
      'Where it went splits the month by category. The bar and the donut show '
          'each share, and the Expenses and Income pages sit side by side.',
      'When it changed shows the spend by day and by week, the running '
          'balance, and a heatmap of the month.',
      'Tap Ledger to return to the list. The All, Expenses and '
          'Income filters narrow the list only.',
      'Every category appears in the legend with its share.',
    ],
  ),
  ManualSection(
    title: 'Budgets and savings',
    group: 'Transactions',
    screen: BudgetsScreen(),
    icon: Icons.speed_rounded,
    summary: 'Set limits and watch what is left.',
    paragraphs: [
      'Set a limit for a category or a trip, for a month, week or year.',
      'The bar fills as you spend. You get a notification near the limit and '
          'another when you pass it.',
      'Use the arrows to review an earlier period. A savings target compares income with spending. Open Money plan → Savings to set money aside. Only money you actually put in a pot is protected.',
      'Choose Year, then Year in review. Tap a month in the chart to see income, spending and the records behind them. Review payment methods and open your largest purchases. Review each currency separately.',
    ],
  ),
  ManualSection(
    title: 'Debts and repayments',
    group: 'Transactions',
    icon: Icons.handshake_outlined,
    screen: SchedulesScreen(debtsOnly: true),
    summary: 'Record money you owe or expect to collect.',
    paragraphs: [
      'In Transactions, tap the handshake beside Budgets. Its badge counts all open debts. You can still tap the icon when the badge disappears.',
      'Tap Add debt and choose I owe or Owed to me. Enter the name, amount and due date. Scheduling leaves your balance unchanged.',
      'Tap To repay or To collect to filter the list. Tap the same total to show both again. Totals stay separate for each currency.',
      'On the due date, open the person from Agenda or Calendar. You can also tap their name above Money out and Money in.',
      'When money changes hands, mark the debt paid or received. If it is already in your ledger, link that transaction to avoid a duplicate.',
    ],
  ),
  ManualSection(
    title: 'Bills and paydays',
    group: 'Transactions',
    icon: Icons.event_repeat_outlined,
    screen: SchedulesScreen(),
    summary: 'Plan rent, mark it paid or link an existing expense.',
    paragraphs: [
      'Open Calendar, then Bills & paydays. Pick a date, repeat interval and optional reminder. A planned bill leaves your balance alone.',
      'If you already logged it, link that expense. Otherwise mark it paid to record it once. Skip or postpone a single payment without changing the series.',
      'Use Settings to choose Gregorian or Nepali dates. Changing the budget calendar takes effect when the current period ends.',
    ],
  ),
  ManualSection(
    title: 'Can I afford this?',
    group: 'Transactions',
    icon: Icons.shopping_bag_outlined,
    screen: MoneyPlanScreen(),
    summary: 'Try a price, check upcoming bills or turn an idea into a savings goal.',
    paragraphs: [
      'Open Plan a purchase. With Rs. 6,200 for everyday use, headphones at Rs. 4,500 leave Rs. 1,700. If rent is Rs. 2,000, you still need Rs. 300.',
      'Under Pay from, choose a category or Unallocated after bills. The amount you can spend from a category may be lower than its balance if you have bills due.',
      'Save idea keeps the price and category. Review expense opens a draft. Only Save expense deducts the cost.',
      'Safe to spend today spreads unallocated money over the remaining days. A bill covered by its category is counted only once.',
    ],
  ),
  ManualSection(
    title: 'Divide a payday',
    group: 'Transactions',
    icon: Icons.savings_outlined,
    screen: MoneyPlanScreen(),
    summary: 'Set money aside for savings, then plan spending by category.',
    paragraphs: [
      'Open Transactions → Money plan → Add money to record income once. For a salary of Rs. 80,000, choose Put into savings and enter 10,000. You have Rs. 70,000 for everyday spending. You can also move unallocated money into Savings later.',
      'Choose Add category to give Kitchen Rs. 5,000. Use Group categories later to put Kitchen and other categories together. You can also start with Add group. Give Home Rs. 12,000 and assign Rs. 5,000 to Kitchen within it. You have Rs. 7,000 left to divide.',
      'When you add an expense, pick Kitchen under From Money plan. A grocery bill of Rs. 500 leaves Rs. 4,500 in Kitchen. Open Kitchen → View purchases for the notes and amounts. Choose Move money → Return to group to keep part of the balance in Home.',
      'Tap Plan tools at the top right to edit the month or organise categories. A group preset starts with an equal split. Tap Change split to adjust each amount before saving. You can leave some money in the group.',
      'An earlier purchase in the same month counts towards its new category. Check Already spent and From unallocated before you save. When you move money, tap Undo to reverse the transfer.',
      'Save preset remembers this month’s amounts. Reuse it from Payday options. Unused balances carry over. Editing this month’s plan replaces the amounts you added this month. Setting an amount to 0 keeps the purchases and carryover.',
      'Short on a purchase? Check the funding choices before saving. Taking money from a savings pot asks for confirmation.',
    ],
  ),
  ManualSection(
    title: 'Monthly and yearly reviews',
    group: 'Transactions',
    icon: Icons.receipt_long_outlined,
    screen: ReviewsScreen(),
    summary: 'Find a change in spending, inspect records or share a PDF.',
    paragraphs: [
      'For a monthly PDF, turn on Monthly receipt to print your totals beside the previous month’s figures.',
      'On Overview, tap Review. Choose the period and currency. Open a total to see what contributed to it.',
      'Turn on Monthly review reminder in Settings to revisit the month that just ended at 9 am on the first day of the next budget month.',
      'Choose which sections to include in your PDF. Check private notes, places and the transaction list before sharing.',
    ],
  ),
  ManualSection(
    title: 'Journeys',
    group: 'Trips and packing',
    screen: JourneysScreen(),
    missionId: 'journey',
    icon: Icons.route_rounded,
    summary: 'Plan a route, mark arrivals and finish the trip.',
    paragraphs: [
      'Start a trip with New journey. Enter the origin, the destination and '
          'the start. More options holds the end, stops, notes and a pack link.',
      'Use Edit journey in the top menu to rename a trip, change the endpoints or correct its start. A later start lets you choose whether to trim earlier GPS points.',
      'Choose Split expenses under Spent. Add everyone, mark yourself and choose who paid for each expense. Open the trip summary to see who owes whom.',
      'Use Share summary in the top menu for a picture of your progress. The name and route sketch start hidden. A sketch needs enough path left after trimming at least 300 m around each end. Check the preview as a route can still be recognisable.',
      'Tap the receipt button beside View journey to record an expense on the running trip. Search past trips by title, endpoint or stop.',
      'Trips groups journeys by month. Upcoming trips sit in their own group '
          'and offer Start now.',
      'Tap the information button beside the trip name to find the '
          'planned end, notes, photos, places, shared and log.',
      'Open Share journey and choose Journey book for an illustrated stop journal. Turn on Show stop names to include stays with known arrival and departure times. Tap each stop below the preview to add a photo, icon or note.',
      'Stops along the route shares the full recorded path and both endpoints. Only stops matched to the recording get pins. Check the preview before sharing.',
      'At the destination the app asks "Complete this journey?". Mark arrived '
          'at a stop when you get there.',
      'With Record trip path on, the app records where you travel while a '
          'trip runs. It keeps recording with the app in the background and '
          'shows a tracking notification.',
      'With automatic stops on, the app can record a saved place when you arrive. If you '
          'forget to end, the app asks later. End at the arrival time, or name '
          'your real last stop.',
      'The heading-home sheet can start a return trip to Home. Open Map from a '
          'journey to see its stops, recorded path and spending.',
    ],
  ),
  ManualSection(
    title: 'Stops and recorded paths',
    group: 'Trips and packing',
    icon: Icons.route_outlined,
    screen: RoadComparisonScreen(),
    summary:
        'Check a stop suggestion or compare a recording with roads in Nepal.',
    paragraphs: [
      'With recording on, staying in one place can trigger a stop suggestion. Confirm it later and the original arrival estimate is kept. Ignore dismisses it until you leave.',
      'Look under Settings for Suggest a stop after. A gap in GPS stays a gap. Numbered pins show the stop order when there is no path.',
      'The map hides movement during a confirmed stop. Dashes link nearby arrival and departure points when there is evidence for both. Signal outages stay open. Tap the GPS gap count for times and reasons.',
      'Open Map on a recorded journey to see the path first. Use Layers for spending, places and photos. Pan to explore, use the target to follow the latest fix, or fit the whole route again.',
      'On a completed trip, tap Replay journey to follow the recorded GPS path. Press Play, change speed or drag the timeline. Stops and gaps briefly hold the marker. With reduced motion, use the step buttons or drag to explore.',
      'Tap the travel mode to choose Walking, Cycling, Driving or Recorded GPS. The app uses offline Nepal roads to align likely matches while the map is open. Uncertain points and your original distance stay unchanged. Compare paths is available after a trip.',
    ],
  ),
  ManualSection(
    title: 'Favourite routes and arrival alerts',
    group: 'Trips and packing',
    icon: Icons.home_outlined,
    screen: CommutesScreen(),
    summary: 'Save a commute, estimate travel time and get an alert at your destination.',
    paragraphs: [
      'Save the start and destination as places. A favourite route keeps its direction, travel method and variant. The return journey has its own history.',
      'Usual route makes occasional checks. Its reference line comes from an earlier recording. Choose full recording to capture the path you take today.',
      'After three comparable journeys you can see a typical travel time. It uses your history and cannot see live traffic.',
      'On a journey from Home to College, the alert is for College. Opening Places at home stays quiet. Commute privacy can separately suggest forgotten journeys for seven days.',
    ],
  ),
  ManualSection(
    title: 'Shared trips',
    group: 'Trips and packing',
    screen: JourneysScreen(),
    icon: Icons.group_rounded,
    summary: 'Add people, record who paid and settle up.',
    paragraphs: [
      'Choose Split expenses on the journey. Add people, then say which one you are.',
      'Each expense records who paid. The summary shows the fewest payments '
          'that clear the trip.',
      'Mark a payment paid when someone pays it. The summary says "Everyone '
          'is even." and lists the settled payments. Reopen puts every tick '
          'back to outstanding.',
      'A reimbursement never enters the ledger. Income would count the same '
          'money twice.',
      // The three limitations live in ONE constant, shared with the Trip
      // summary's info sheet, so the manual and the screen cannot disagree.
      ...tripSharedNotes,
    ],
  ),
  ManualSection(
    title: 'Packing',
    group: 'Trips and packing',
    screen: ChecklistsScreen(),
    missionId: 'pack',
    icon: Icons.checklist_rounded,
    summary: 'Build a pack, reuse a preset and tick items off.',
    paragraphs: [
      'Check off the next items on the Pack tab. Tap the number left to pack to open the unfinished items. Inside a pack, use Show unpacked items or Show all items to switch views.',
      'Everyday Essentials starts with a reusable list. Edit a saved preset from its menu. Settings → Alerts → Check my pack at stops reminds you about unchecked items in a linked pack.',
      'Save a list as a preset and add it to another trip. A preset keeps the '
          'original list where it was.',
      'Pack progress shows on the journey card and on the Journey widget.',
    ],
  ),
  ManualSection(
    title: 'Places',
    group: 'Places and tools',
    screen: LocationsScreen(),
    icon: Icons.place_rounded,
    summary: 'Save places for journeys and expenses.',
    paragraphs: [
      'Tap Place card while adding a place. The map pin uses its colour, pattern and icon. When a new transaction has a nearby location fix, you can confirm the saved place or skip it.',
      'Settings → Journeys → Place timeline records visits to saved places while TBRN Carry is open. It starts off. The last 200 visits stay on this phone and you can clear them at any time.',
      'Open a saved place and tap the pin to keep it at the top. Tap the brush to change its card, pattern strength or icon. Stillwater, Switchbacks and Ginkgo are available offline.',
      'Choose Create or import to copy a card prompt, open a JSON file or paste JSON. Tap Save design. A full backup includes your imported cards.',
      'Search saved places by typing the words in any order. Use Sort to switch between saved order, name and recent activity. Save a place with a name, coordinates and an icon. Use where I am '
          'or paste a Google Maps link. Short links need internet access. Check the suggested name and pin before saving.',
      'Swipe left or hold a place row for actions such as editing or archiving.',
      'Notify distance controls how close you must be for arrival alerts and '
          'automatic stops.',
      'Notify when I arrive works only when this place is the destination of an active journey with GPS checks. Passing it on another trip stays quiet.',
    ],
  ),
  ManualSection(
    title: 'The map',
    group: 'Places and tools',
    screen: MapScreen(),
    icon: Icons.map_rounded,
    summary: 'See journeys, spending, photos and places on one map.',
    paragraphs: [
      'Journey, Spending, Photos and Places are layers. Turn off what you do '
          'not need.',
      'Spending markers show the amount. Tap one to see the records behind it.',
      'The target button returns the map to your current location. Without a '
          'fix it is hidden.',
      'In Nepal the map opens with roads stored on your phone. Outside the included area, previews and the online map request visible tiles from OpenStreetMap. Switch sources from the map toolbar.',
      'The map starts on. Open it from a trip to focus on that route. The general map starts with the Journey layer off. Change map access in Settings → Journeys → Enable map.',
    ],
  ),
  ManualSection(
    title: 'Reminders',
    group: 'Places and tools',
    screen: SettingsScreen(),
    icon: Icons.alarm_rounded,
    summary: 'Set daily nudges for money and journeys.',
    paragraphs: [
      'Open Settings → Alerts to change or turn off the daily money reminder. It starts at 8 pm. You can also set a separate journey reminder.',
      'In Alerts, turn on Midweek plan for Wednesday spending checks or Weekend review for Friday bills. Both arrive around 6 pm.',
      'The money reminder uses a banknote icon. The journey reminder uses a '
          'backpack.',
      'Reminders need notification permission. The Alerts row reports what '
          'the phone will do.',
    ],
  ),
  ManualSection(
    title: 'Widgets',
    group: 'Places and tools',
    screen: WidgetsScreen(),
    icon: Icons.widgets_rounded,
    summary: 'Put the balance or the live trip on the home screen.',
    paragraphs: [
      'Open Widgets from Settings. Hide amounts and Nudge voice are above the previews. Tap a preview to change its size, corners or theme. Save style updates existing widgets. Save and add also asks Android to pin one.',
      'At a glance shows the date and the Overview scenery. Use Hide money for the illustration alone. Transactions, Graphs and Nudge each have an optional illustrated style.',
      'Transactions shows the balance, the category donut and the newest rows. '
          'Journey shows the live trip. The nudge card comments on quiet days.',
      'Budget shows everyday money. Resize for categories and bills. Choose which category appears first in Settings, Widgets.',
      'Commute opens your chosen favourite. Hide widget amounts also hides the route on this widget.',
    ],
  ),
  ManualSection(
    title: 'Your own categories',
    group: 'Places and tools',
    screen: CategoryManagementScreen(),
    icon: Icons.category_rounded,
    summary: 'Add a category for anything the built-ins miss.',
    paragraphs: [
      'Search Settings for Categories, then choose Expenses or Income. Each row shows this month’s personal activity. Open its history to inspect the entries, or set a monthly limit for an expense category.',
      'Add one: name it, choose an icon and a colour, then save. It appears '
          'in the add form straight away.',
      'A custom category can take a budget like any built-in.',
    ],
  ),
  ManualSection(
    title: 'Your data',
    group: 'Places and tools',
    screen: SettingsScreen(),
    icon: Icons.storage_rounded,
    summary: 'Back up, restore, export a month and erase the phone copy.',
    paragraphs: [
      'Full backups include imported islands, themes, their schedules and your widget styles.',
      'Back up all data writes one JSON file. Restore from backup replaces the '
          'phone copy, so make a backup first.',
      'On Android, turn on Automatic backup and choose a private folder. '
          'TBRN Carry saves now, then daily, weekly or monthly. It checks the new '
          'file before removing its last copy. Keep the JSON private. A synced '
          'folder protects against a lost phone. Restoring or clearing records '
          'stops the schedule until you turn it back on.',
      'Export this month as CSV writes one month for a spreadsheet. Import '
          'transactions from CSV reads it back and skips rows it already has. A '
          'file with only the first five columns still imports.',
      'Remove all data erases the phone copy. There is no undo.',
    ],
  ),
];
