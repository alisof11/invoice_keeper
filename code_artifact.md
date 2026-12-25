# Progress Summary: `invoice_keeper` (Trash / Soft Delete Feature)
**Date:** 2026-12-24  
**Project Path:** `D:\ali\invoice_keeper`  
**Stack:** Flutter (3.50.2 / Dart 3.14.2) • SQLite (`sqflite`) • Windows 11 / VS Code • Test Device: Samsung Galaxy Note20 Ultra (`SM N986B`)

---

## 1. Current Goal
Implement a clean, safe **Trash (Soft Delete)** feature in `invoice_keeper` with:
- Soft-delete & restore for **Invoices** and/or **Trader accounts** (to be confirmed on resume).
- Automatic balance reversal when an invoice is moved to trash, and balance reinstatement upon restore.
- Permanent delete protection using device lock (`DeviceAuthService`).
- Centralized UI updates via `DBHelper.instance.dataVersion`.

---

## 2. Current State (Clean Baseline)
To eliminate persistent analyzer errors (`Undefined class 'Future'` and `Undefined class 'List'`), we rolled back cleanly to the stable v1 baseline:
- **`lib/database/db_helper.dart`**: Restored to the **v1 baseline** (no `is_deleted` / `deleted_at` columns, no trash methods yet). Keeps `dataVersion`, `notifyDataChanged()`, `factoryReset()`, and `settleInvoicePayment()`.
- **`lib/screens/trash_screen.dart`**: **Deleted** to remove remaining errors.
- **IDE Status**: **0 errors** in VS Code (all red files cleared).

---

## 3. What Happened Earlier (Lessons Learned)
- Adding Trash directly before inspecting all dependent files (`models`, `device_auth_service`, `settings_screen`, `backup_screen`) caused broken references and analyzer noise (`db_helper.dart` had an earlier unsaved state in VS Code and `trash_screen.dart` had duplicate/leftover lines).
- **Agreed Workflow**: Inspect the exact existing files in small batches **before** writing the new Trash v2 implementation, and always deliver **complete full-file replacements** (no partial snippets).

---

## 4. Next Step (Start Here on Resume)
Share **Batch 1** of the current files (and confirm whether Trash should cover **Invoices only** or **Invoices + Trader accounts**):

### Batch 1 (Required First)
1. `lib/database/db_helper.dart` (confirm current saved version)
2. `lib/models/invoice.dart`
3. `lib/models/trader.dart`
4. `lib/services/device_auth_service.dart`

### Batch 2 (Delete Entry Points & Navigation)
5. `lib/screens/new_invoice_screen.dart`
6. `lib/screens/traders_screen.dart`
7. `lib/screens/settings_screen.dart` (or wherever Trash should be opened from)

### Batch 3 (Optional Safety Check)
8. Backup/restore files (e.g., `lib/screens/backup_screen.dart`) to ensure SQLite v2 upgrade compatibility.
.3