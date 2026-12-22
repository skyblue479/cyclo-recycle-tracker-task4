# Task 3 Screenshot Checklist – Report Sections 7.3–7.5

Capture the app at a readable mobile resolution. For each workflow, capture the input screen, validation/error state and successful output state. Avoid showing real passwords or personal user data.

## 7.3.1 Admin Login

- [ ] Login screen with Cyclo branding and username/password fields.
- [ ] Empty username/password validation messages.
- [ ] Incorrect credentials error message.
- [ ] Password visibility toggle (hidden and visible states).
- [ ] Successful login and Admin Dashboard.

## 7.3.2 View All Records & Pending Queue

- [ ] Dashboard KPI cards: pending, approved, rejected, verified weight, points credited and total records.
- [ ] All Submissions list showing user, ID, centre, material, weight, estimated/awarded points, timestamp and status.
- [ ] Pending Admin Verification filter and pending count badge.
- [ ] Search by user, ID, centre or material.
- [ ] Material filter chips.
- [ ] Empty result state after applying a filter that matches no records.

## 7.3.3 Verify / Approve & Update Record

- [ ] Full submission details screen.
- [ ] Photo evidence preview and fullscreen zoom; also capture seeded placeholder/fallback state.
- [ ] Photo evidence disclaimer.
- [ ] Verified weight/material edit and live recalculated points.
- [ ] Invalid/zero/negative/over-limit weight validation.
- [ ] Approval confirmation showing final weight and points.
- [ ] Successful approval message and updated Approved status.
- [ ] User Rewards balance after approval.
- [ ] User History record showing Approved.
- [ ] Reject dialog with preset reasons and custom reason.
- [ ] Empty rejection reason validation.
- [ ] Successful rejection with reason and zero credited points.
- [ ] User History notification/status for rejected record.

## 7.3.4 Delete Record

- [ ] Delete confirmation dialog.
- [ ] Successful deletion confirmation.
- [ ] Dashboard KPI and record list after deletion.
- [ ] If deleting an approved record, show that its contribution is removed from the derived balance.

## 7.3.5 Logout

- [ ] Logout confirmation dialog.
- [ ] Admin Login screen after logout.
- [ ] Confirm back navigation cannot reopen the previous protected Admin page.

## 7.4 Advanced Features

- [ ] Recycling Centres list.
- [ ] Create centre form with name, address, operating hours and accepted materials.
- [ ] GPS coordinate helper success or graceful permission/platform fallback.
- [ ] Invalid latitude/longitude validation.
- [ ] Centre edit and delete (including linked-record restriction where applicable).
- [ ] User Locations tab showing Admin-managed centres.
- [ ] User submission dropdown showing the same centre list.
- [ ] Notification after approval and rejection.
- [ ] Admin notification list and broadcast announcement form.
- [ ] User Home showing the corresponding notification.
- [ ] Material rates list, create/edit/delete and changed rate in User submission estimate.

## 7.5 CRUD Operations Summary

- [ ] Screenshot/table showing Create, Read, Update and Delete coverage for users, admins, submissions, centres, materials and notifications.
- [ ] Explain that users/admins CRUD methods exist in the repository, but no separate admin account-management screens are included in Task 3.
- [ ] Note that the current implementation is in-memory; Task 4 must persist the data and map display keys to database foreign keys.
- [ ] Include the atomic approve-and-credit transaction in the integration explanation.
