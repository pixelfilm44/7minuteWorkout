# Total Fit — iOS app

Total Fit (formerly 7 Minute) is a native SwiftUI version of the web workout timer, with a Nutrition tab for meals, barcode scanning, Claude meal-photo estimates, Apple Health sync and trends.

## Run it on your iPhone

1. Open `SevenMinute.xcodeproj` in Xcode.
2. Select the **SevenMinute** target › **Signing & Capabilities**, set **Team** to your Apple ID (a free personal team works).
   If Xcode says the bundle ID is taken, change `com.jeffmielke.sevenminute` to something unique.
3. Plug in your iPhone, pick it as the run destination and press **Run**.
   With a free team the app expires after 7 days; just run it again from Xcode.
4. In the app, go to **Profile › Meal photo analysis** and paste an Anthropic API key to turn on photo estimates.

The barcode scanner and camera need a real device; in the Simulator you can type a barcode number or pick a photo from the library.

## Project layout

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing files run:

```bash
cd ios && xcodegen generate
```

| Folder | What's there |
|---|---|
| `App/` | App entry point and tabs |
| `Workout/` | Timer engine, narration (AVSpeechSynthesizer), workout screen |
| `Nutrition/` | Diary, add-food flow, barcode scanner, meal photo, quick add |
| `Today/` | Daily stats, a 0–100 stress score from Apple Watch heart rate and HRV against your 60-day baseline, and an energy level from sleep, recovery, stress and activity |
| `Trends/` | Calorie, macro, stress, energy and weight charts, streak |
| `Profile/` | Body stats, goals, Apple Health and API key settings, onboarding |
| `Services/` | Apple Health, stress score math, Open Food Facts, Claude meal analysis, Keychain |
| `Models/` | SwiftData records, profile and calorie/macro math |

## Data sources

- **Food search and barcodes:** [Open Food Facts](https://world.openfoodfacts.org), free and open.
- **Meal photos:** the Claude API (`claude-opus-5-5`), called directly with your own key, which is kept in the Keychain.
- **Calorie goal:** Mifflin–St Jeor resting rate × activity level, adjusted for your weekly goal. Workouts add to each day's budget.
