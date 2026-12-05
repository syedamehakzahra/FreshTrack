# FreshTrack

A robust, cross-platform food inventory and expiry management mobile application built with **Flutter**, **Firebase Authentication**, **Cloud Firestore**, and **TheMealDB API**. FreshTrack empowers households and individuals to minimize food waste, track food expenditures in Pakistani Rupees (PKR), discover recipes matching existing pantry ingredients, and receive timely local expiry notifications.

---

## Table of Contents

1. [Project Title](#1-project-title)
2. [Project Overview](#2-project-overview)
3. [Problem Statement](#3-problem-statement)
4. [Project Objectives](#4-project-objectives)
5. [Features and Functionality](#5-features-and-functionality)
6. [Technology Stack](#6-technology-stack)
7. [Application Architecture](#7-application-architecture)
8. [Firebase Integration](#8-firebase-integration)
9. [Firestore Database Structure](#9-firestore-database-structure)
10. [Authentication and User Data Isolation](#10-authentication-and-user-data-isolation)
11. [Food Inventory and Expiry Management](#11-food-inventory-and-expiry-management)
12. [Waste and Consumption Tracking](#12-waste-and-consumption-tracking)
13. [Recipe Discovery Using TheMealDB API](#13-recipe-discovery-using-themealdb-api)
14. [Local Expiry Notifications](#14-local-expiry-notifications)
15. [Testing and Quality Assurance](#15-testing-and-quality-assurance)
16. [Project Setup and Installation](#16-project-setup-and-installation)
17. [Firebase Configuration Instructions](#17-firebase-configuration-instructions)
18. [Android Build Instructions](#18-android-build-instructions)
19. [Team Information](#19-team-information)

---

## 1. Project Title

**FreshTrack** — Smart Food Inventory & Expiry Management System.

---

## 2. Project Overview

Household food waste is a pervasive global issue driven primarily by forgotten expiration dates, over-purchasing, and inefficient inventory management. FreshTrack addresses this challenge by providing an intuitive, reliable mobile assistant that tracks perishable goods across distinct storage environments (Fridge, Freezer, Pantry).

The application combines:
- **Server-Authoritative Concurrency Control:** Atomic Firestore transactions prevent duplicate records when identical items are restocked simultaneously.
- **Dynamic Expiry Scheduling:** Calendar-date comparisons classify goods into actionable alerts (Normal, Expiring Soon, Urgent, Expires Today, Expired).
- **Proportional Financial Accounting:** Calculates financial loss and consumed savings in PKR when single units or bulk batches are used.
- **Zero-Waste Recipe Integration:** Directly feeds available pantry ingredients into TheMealDB API to recommend practical dishes before food spoils.
- **Reliable Local Notifications:** Automatically schedules 9:00 AM local-time device alarms 3 days prior, 1 day prior, and on the date of expiry.

---

## 3. Problem Statement

Modern consumers frequently encounter three critical breakdowns in everyday grocery management:
1. **Visibility Deficit:** Items stored in freezers or pantry depths are overlooked until past their prime, causing unnecessary health hazards and financial losses.
2. **Disconnect Between Inventory and Cooking:** Even when consumers know food is expiring, finding recipes that use those specific ingredients requires tedious manual searching.
3. **Restocking and Shopping Friction:** Re-purchasing staple goods involves fragmented notes without insight into previous consumption rates or waste patterns.

FreshTrack unifies inventory monitoring, intelligent shopping workflows, waste auditing, and recipe discovery in a single cohesive platform.

---

## 4. Project Objectives

- **Eliminate Food Spoilage:** Surface prioritized warnings for goods requiring immediate consumption.
- **Quantify Waste Impact:** Provide transparent metrics, financial cost summaries, and an efficiency rating reflecting household conservation habits.
- **Maintain High Reliability:** Guarantee data integrity across unstable mobile networks using chunked, bounded Firestore transactions.
- **Ensure Multi-User Security:** Isolate each user's records strictly within authenticated Firestore security boundaries.
- **Provide Frictionless Discovery:** Deliver asynchronous recipe discovery with robust request cancellation and ingredient-based filtering.

---

## 5. Features and Functionality

| Feature | Description | Implementation Status |
|---|---|---|
| **Secure Authentication** | Email and password sign-up and login powered by Firebase Auth with persistent session state. | Implemented |
| **User Data Isolation** | Granular subcollections under `users/{userId}` governed by server-side Firestore security rules. | Implemented |
| **Inventory Management** | Add, edit, and delete food items with storage location (`Fridge`, `Freezer`, `Pantry`), quantity, and optional PKR pricing. | Implemented |
| **Deterministic Batching** | Automatically groups matching food items via SHA-256 batch document IDs to prevent duplicate clutter. | Implemented |
| **Official Expiry Alerts** | 5-tier calendar schedule: Normal (>7d), Expiring Soon (4–7d), Urgent (1–3d), Expires Today (0d), Expired (<0d). | Implemented |
| **Smart Filtering & Search** | Real-time name/category query matching combined with location chips and non-overlapping summary filters. | Implemented |
| **Action Transitions** | Swipe right to consume (saved food) or left to discard (waste), supporting single-unit or partial quantity logging. | Implemented |
| **Proportional PKR Value** | Pro-rates unit cost against original baseline quantities during partial consumption or waste events. | Implemented |
| **Comprehensive Analytics** | Track total items, consumed counts, wasted counts, monetary loss, and dynamic household efficiency score. | Implemented |
| **Smart Shopping List** | Manage shopping items with duplicate merge detection, checked batch deletion, and stepper quantity controls. | Implemented |
| **Buy Again Suggestions** | Derives restock recommendations directly from historical consumption and waste logs. | Implemented |
| **Bounded Restocking** | Single and bulk restock moves shopping items to Pantry using bounded transaction chunks (<=75 items/chunk). | Implemented |
| **TheMealDB Integration** | Search dishes, discover recipes, inspect ingredients, and view step-by-step cooking instructions with timeouts. | Implemented |
| **Pantry Recipe Filter** | Quick-tap ingredient chips derived from unexpired pantry stock to filter matching recipes instantly. | Implemented |
| **Local Reminders** | 9:00 AM local device notifications at 3 days before, 1 day before, and day-of expiry. | Implemented |
| **Foreground Sync** | Automatically reconciles notification alarms with Firestore changes without redundant reads or duplicate listeners. | Implemented |
| **Test Notification** | Dedicated AppBar action providing instant system-tray verification of notification channels and permissions. | Implemented |

---

## 6. Technology Stack

- **Framework:** [Flutter](https://flutter.dev/) (SDK `>=3.4.0 <4.0.0`, verified on Flutter 3.47.9 / Dart 3.13.7)
- **Programming Language:** [Dart](https://dart.dev/)
- **Backend & Cloud Services:**
  - **Firebase Authentication:** User session lifecycle, credential validation, and sign-out.
  - **Cloud Firestore:** Real-time NoSQL cloud database for inventory, shopping lists, and waste audits.
- **Local Notifications & Time:**
  - `flutter_local_notifications: ^22.3.3`: Local device notification delivery and scheduled alarms.
  - `flutter_timezone: ^5.1.1`: Native IANA device timezone detection.
  - `timezone: ^0.11.2`: Timezone database and local calendar-time arithmetic.
- **External Web API:**
  - [TheMealDB REST API](https://www.themealdb.com/api.json/v1/1/): Global recipe search, ingredient lookup, and meal details.
- **Android Toolchain:**
  - Android Gradle Plugin `9.1.0`
  - Java Development Kit: JDK 17
  - Core Library Desugaring (`com.android.tools:desugar_jdk_libs:2.1.4`)
  - Target SDK: 36 (Android 16 compatibility)

---

## 7. Application Architecture

FreshTrack adheres to a modular, layered service architecture prioritizing predictability, testability, and clear separation of concerns.

```
lib/
├── firebase_options.dart         # Generated FlutterFire configuration
├── main.dart                     # App initialization, AuthGate, theme, and lifecycle routing
├── models/                       # Immutable domain models and data transfer serialization
│   ├── food_item.dart            # Pantry inventory model, batching hashes, and expiry rules
│   ├── recipe.dart               # TheMealDB recipe and ingredient parsing
│   ├── shopping_item.dart        # Shopping list items and Buy Again recommendations
│   └── waste_log.dart            # Historical consumption and disposal log model
├── screens/                      # User interface and reactive presentation layer
│   ├── add_edit_screen.dart      # Food item creation and editing dialog
│   ├── home_screen.dart          # Primary Pantry inventory, summary cards, and quick actions
│   ├── login_screen.dart         # Authentication screen (Sign In & Sign Up)
│   ├── main_navigation_screen.dart # Persistent IndexedStack bottom navigation bar
│   ├── recipe_detail_screen.dart # Comprehensive recipe view (ingredients, steps, source)
│   ├── recipe_screen.dart        # Recipe exploration and pantry ingredient filters
│   ├── shopping_screen.dart      # Shopping list, Buy Again shelf, and bulk restock
│   └── stats_screen.dart         # Waste analytics, financial metrics, and efficiency score
├── services/                     # Business logic, cloud integration, and external APIs
│   ├── food_service.dart         # Inventory mutations, action transitions, and Firestore transactions
│   ├── notification_service.dart # Local notification scheduling, ID hashing, and foreground sync
│   ├── pantry_store.dart         # Abstract persistence interface enabling atomic testing
│   ├── recipe_service.dart       # TheMealDB HTTP client, timeouts, and query encoding
│   ├── shopping_service.dart     # Shopping list operations, suggestion engine, and chunked restocking
│   ├── stats_service.dart        # Consumption and waste log streams
│   └── user_service.dart         # User document provisioning and profile verification
└── utils/                        # Shared utility functions and formatting helpers
    ├── hash_utils.dart           # Deterministic SHA-256 string hashing
    └── price_formatter.dart      # Pakistani Rupee (PKR / Rs.) currency formatting
```

### Data Flow Architecture
1. **User Interaction:** The user interacts with responsive Flutter widgets (e.g. `HomeScreen`, `ShoppingScreen`, `RecipeScreen`).
2. **Service Delegation:** Screen controllers dispatch intent to dedicated services (`FoodService`, `ShoppingService`, `RecipeService`).
3. **Firestore Atomic Commit:** Services execute mutations through atomic transactions or write batches to ensure multi-device integrity.
4. **Side-Effect Notification Hooks:** Following a successful Firestore commit, `NotificationService` updates or cancels device reminder alarms without blocking database operations.
5. **Reactive UI Updates:** Real-time Firestore streams (`snapshots()`) update UI states automatically across all screens.

---

## 8. Firebase Integration

FreshTrack utilizes Firebase as its managed backend:
- **Authentication:** `FirebaseAuth.instance` validates user credentials via email/password. Auth state transitions are monitored reactively through `StreamBuilder<User?>` inside `AuthGate`.
- **Cloud Firestore:** Used for persistent storage. Network queries use offline caching capabilities and optimistic local concurrency resolution.
- **Non-Blocking Strategy:** External side effects (such as local notification updates) execute strictly after Firestore operations succeed. If notification scheduling fails, database writes remain committed and error diagnostics are logged via `debugPrint`.

---

## 9. Firestore Database Structure

Data is partitioned per user under the top-level `users` collection to guarantee isolation:

```
users/{userId}/
│
├── items/{itemBatchId}
│   ├── name: string               # Food item display name
│   ├── category: string           # Category (Dairy, Produce, Meat, Bakery, Pantry, Frozen, etc.)
│   ├── storageLocation: string    # Storage location (Fridge, Freezer, Pantry)
│   ├── quantity: number           # Active remaining units
│   ├── originalQuantity: number   # Baseline stock quantity before partial consumption
│   ├── totalPrice: number?        # Optional total purchase cost in PKR
│   └── expiryDate: timestamp      # Calendar expiration timestamp
│
├── shopping_list/{shoppingId}
│   ├── name: string               # Shopping item display name
│   ├── normalizedName: string     # Lowercase whitespace-trimmed name for duplicate merging
│   ├── category: string           # Food category
│   ├── storageLocation: string    # Preferred destination storage location
│   ├── quantity: number           # Units to purchase
│   ├── isChecked: boolean         # In-cart purchase status
│   ├── source: string             # Origin (manual, pantry, buy_again)
│   ├── createdAt: timestamp       # Entry creation timestamp
│   └── updatedAt: timestamp       # Last modification timestamp
│
└── waste_logs/{logId}
    ├── foodName: string           # Historical food name
    ├── category: string           # Food category
    ├── quantity: number           # Units processed in this action
    ├── action: string             # Action type ('consumed' | 'wasted')
    ├── timestamp: timestamp       # Event timestamp
    ├── sourceItemId: string       # Reference to originating pantry batch doc ID
    ├── originalQuantity: number   # Baseline stock at time of action
    ├── originalTotalPrice: number?# Baseline total cost in PKR
    └── financialValue: number?    # Proportional value (Rs.) allocated to this event
```

---

## 10. Authentication and User Data Isolation

### Security Rules (`firestore.rules`)
All database access is constrained by server-enforced security rules preventing unauthorized reading or writing across user boundaries:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId} {
      allow read, write: if request.auth != null && request.auth.uid == userId;

      match /{subcollection}/{document=**} {
        allow read, write: if request.auth != null && request.auth.uid == userId;
      }
    }
  }
}
```

### Sign-Out Isolation
When a user signs out:
1. `AuthGate` detects the transition from an active `uid` to `null`.
2. `NotificationService.instance.cancelAll()` cancels all pending reminder alarms on the device.
3. In-memory streams and snackbars clear, preventing reminder or state crossover between accounts.

---

## 11. Food Inventory and Expiry Management

### Official Expiry Alert Schedule
FreshTrack enforces a standardized 5-tier expiry alert schedule across all screens:

| Days Remaining | Alert Level | Status Label | Visual Indicator | Notification Scheduled |
|---|---|---|---|---|
| **> 7 days** | `normal` | Normal | Green outline | No (too far in future) |
| **4 to 7 days** | `expiringSoon` | Expiring Soon | Amber warning | Yes (at 3 days remaining) |
| **1 to 3 days** | `urgent` | Urgent | Deep Orange | Yes (at 1 day remaining) |
| **0 days** | `expiresToday` | Expires Today | Red badge | Yes (at 9:00 AM on expiry day) |
| **< 0 days** | `expired` | Expired | Dark Red | No (already expired) |

### Calendar Date Comparison
Remaining shelf-life is calculated using calendar day arithmetic (`DateTime(year, month, day)`), avoiding arbitrary 24-hour hour-count skew caused by Daylight Saving Time, late-night grocery additions, or timezone offsets.

### Deterministic Batch Identity
When items share identical critical attributes (normalized name, category, storage location, expiry calendar day, and priced/unpriced status), FreshTrack computes a deterministic document ID:
```
batch_{SHA256(normalizedName|category|storageLocation|expiryDay|pricedStatus)}
```
Concurrent taps and restocking operations merge into the matching document rather than creating redundant duplicate records.

---

## 12. Waste and Consumption Tracking

### Proportional Value Calculation
When a user consumes or discards a portion of a batch, FreshTrack calculates the exact proportional monetary value:
$$\text{Financial Value} = \frac{\text{Total Price}}{\text{Original Quantity}} \times \text{Action Quantity}$$

If an item is unpriced, the action is logged cleanly with a `null` financial value without breaking calculation pipelines.

### Waste Statistics & Efficiency Score
`StatsScreen` computes household metrics from historical `waste_logs`:
- **Total Tracked Items:** $\text{Consumed Count} + \text{Wasted Count}$
- **Household Efficiency Score:**
  $$\text{Efficiency \%} = \left(\frac{\text{Consumed Count}}{\text{Consumed Count} + \text{Wasted Count}}\right) \times 100$$
- **Monetary Loss:** Sum of `financialValue` across all `wasted` logs in PKR (`Rs.`).
- **Monetary Saved:** Sum of `financialValue` across all `consumed` logs in PKR (`Rs.`).

---

## 13. Recipe Discovery Using TheMealDB API

- **Ingredient-Based Discovery:** Tapping the "Recipes" tab lists ingredients from unexpired pantry items. Tapping an ingredient chip queries TheMealDB's `filter.php?i={ingredient}` endpoint.
- **Global Search:** Users can search dishes globally via `search.php?s={query}`. Queries are properly URI-encoded to prevent malformed HTTP requests.
- **Stale Response Protection:** Employs a monotonic request token (`_requestToken`) guard that drops slow or out-of-order network responses, ensuring newer user selections are never overwritten by older asynchronous results.
- **Network Resilience:** Every HTTP request is protected by a strict 10-second timeout, graceful error snackbars, and retry buttons.

---

## 14. Local Expiry Notifications

- **Alarm Timing:** Reminders are scheduled at **9:00 AM local time**:
  1. 3 days before expiry
  2. 1 day before expiry
  3. On the day of expiry
- **Deterministic 32-Bit Notification IDs:**
  $$\text{ID} = 1000 + (\text{SHA256}_{29\text{-bit}}(\text{itemId}) \times 3) + \text{typeIndex}$$
  Guarantees non-colliding, positive integer IDs within standard signed 32-bit limits (`[-2^31, 2^31 - 1]`), disjoint from the test notification ID (`1`).
- **Partial Consumption Preservation:** Reducing stock quantity preserves reminder alarms. Alarms are cancelled only when an item is fully removed (`quantity == 0` or deleted).
- **Foreground Pantry Synchronization:** When the app resumes or receives Firestore stream updates, `syncWithPantryItems()` cancels stale alarms and schedules missing reminders without making extra database reads.
- **Test Notification Option:** Tapping the notification icon in the Pantry AppBar dispatches an immediate test notification to verify OS notification tray delivery and channel creation.

---

## 15. Testing and Quality Assurance

FreshTrack contains a comprehensive automated test suite spanning unit tests, integration tests, concurrency simulations, and UI widget tests:

```bash
flutter test
```

### Test Coverage Highlights
1. **Model Tests (`test/models_test.dart`):**
   - Validates official expiry alert thresholds across all day offsets.
   - Verifies calendar-date boundary calculations (midnight transitions, leap years, timezone offsets).
   - Validates proportional PKR price calculations and `WasteLog` deserialization.
2. **Notification Tests (`test/notifications_test.dart`):**
   - Deterministic 32-bit ID generation and collision resistance across hundreds of batches.
   - 9:00 AM local-time trigger calculations for year-end, month-end, and same-day bounds.
   - Full vs partial consumption notification cancellation and preservation.
   - Resilient non-blocking execution when platform notification gateways throw exceptions.
3. **Concurrency & Restock Tests (`test/restock_concurrency_test.dart`):**
   - Transactional serialization of concurrent direct pantry additions and shopping restocks.
   - Bounded chunking (<= 75 items) preventing Firestore 500-op transaction limit violations.
   - Idempotent retries on network failure without doubling pantry stock.
4. **Widget Tests (`test/widget_test.dart`):**
   - `HomeScreen` alert summaries, location chips, and "Send test notification" button.
   - `RecipeScreen` FilterChip toggle selection, deselection restoration, and search clearing.
   - `ShoppingScreen` stepper increment/decrement async error handling and swipe-to-delete undo.

---

## 16. Project Setup and Installation

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (version `3.24.0` or higher; recommended `3.47.x`)
- [Dart SDK](https://dart.dev/get-dart) (`3.5.0` or higher; recommended `3.13.x`)
- [Android Studio](https://developer.android.com/studio) with Android SDK Platform 34/35/36 installed
- Java Development Kit (JDK 17)
- Git

### Installation Steps
1. **Clone the repository:**
   ```bash
   git clone https://github.com/your-username/FreshTrack.git
   cd FreshTrack
   ```

2. **Install Flutter package dependencies:**
   ```bash
   flutter pub get
   ```

3. **Verify local development environment:**
   ```bash
   flutter doctor
   ```

---

## 17. Firebase Configuration Instructions

To run FreshTrack with your own Firebase backend:

1. **Create a Firebase Project:**
   - Navigate to the [Firebase Console](https://console.firebase.google.com/).
   - Click **Add project** and assign a project name (e.g., `freshtrack-app`).

2. **Enable Firebase Authentication:**
   - In the left sidebar, navigate to **Build** > **Authentication**.
   - Click **Get Started** and enable the **Email/Password** sign-in provider.

3. **Enable Cloud Firestore:**
   - Navigate to **Build** > **Firestore Database**.
   - Click **Create database**, select a database location, and start in **Production mode**.
   - Deploy the security rules provided in [Section 10](#10-authentication-and-user-data-isolation).

4. **Register the Android Application:**
   - In Project Settings, click **Add app** > **Android**.
   - Set the package name to `com.example.freshtrack`.
   - Download the generated `google-services.json` file.
   - Place `google-services.json` into:
     ```
     android/app/google-services.json
     ```

5. **Generate FlutterFire Configuration (Optional / CLI):**
   - Alternatively, install the Firebase CLI and run:
     ```bash
     dart pub global activate flutterfire_cli
     flutterfire configure
     ```

*(Note: Never commit private API secrets or production credential files to public source repositories.)*

---

## 18. Android Build Instructions

### Running in Debug Mode on Connected Device / Emulator
```bash
flutter run -d <device_id>
```

### Building the Debug APK
```bash
flutter build apk --debug
```
The compiled APK will be generated at:
```
build/app/outputs/flutter-apk/app-debug.apk
```

### Installing APK via ADB
```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

---

## 19. Team Information

**Course:** Mobile Application Development (MAD)

**Project:** FreshTrack — Smart Food Inventory & Expiry Management

### Team Member IDs:
- **SP23861**
- **SP23865**

---

## Screenshots

Actual application screenshots captured on the Android emulator:

| 1. Login Screen | 2. Pantry Screen | 3. Add Item Screen | 4. Expiry Status & Alerts |
|:---:|:---:|:---:|:---:|
| ![Login Screen](screenshots/01_login_screen.png) | ![Pantry Screen](screenshots/02_pantry_screen.png) | ![Add Item Screen](screenshots/03_add_item_screen.png) | ![Expiry Status](screenshots/04_expiry_status_and_alerts.png) |

| 5. Notification Tray | 6. Shopping List | 7. Recipe Discovery | 8. Statistics & Analytics |
|:---:|:---:|:---:|:---:|
| ![Notification Tray](screenshots/05_notification_tray.png) | ![Shopping List](screenshots/06_shopping_screen.png) | ![Recipe Discovery](screenshots/07_recipes_screen.png) | ![Statistics Screen](screenshots/08_stats_screen.png) |
