# Trademark Registry Protocol

A decentralized on-chain protocol built in Clarity for the Stacks blockchain. It handles the full lifecycle of trademark management: registration, license issuance and activation, usage tracking, ownership transfers, dispute filing, and per-trademark revenue accounting — with fee-based access control and block-height validity enforcement.

---

## Table of Contents

- [Overview](#overview)
- [Constants and Error Codes](#constants-and-error-codes)
- [Data Structures](#data-structures)
- [Admin Functions](#admin-functions)
- [Public Functions](#public-functions)
- [Read-Only Functions](#read-only-functions)
- [Access Control](#access-control)
- [Fee Model](#fee-model)
- [Block-Height Validity](#block-height-validity)

---

## Overview

The protocol is deployed by a single platform administrator (`platform-admin`, set to `tx-sender` at deployment). It supports the following workflows:

1. Register a new trademark with a name, description, category, duration, and optional metadata URI.
2. Issue and activate license agreements between trademark owners and licensees.
3. Log usage of a trademark (only owners or active licensees may do so).
4. Transfer trademark ownership to another principal.
5. Renew a trademark before or after expiry.
6. File disputes against a respondent regarding a specific trademark.
7. Verify usage log entries as a trademark owner.
8. Pause or resume the platform (admin only).

---

## Constants and Error Codes

| Constant | Value | Meaning |
|---|---|---|
| `ERR-UNAUTHORIZED` | `u100` | Caller lacks permission |
| `ERR-NOT-FOUND` | `u101` | Requested record does not exist |
| `ERR-EXPIRED` | `u103` | Trademark or license has expired |
| `ERR-INVALID-PARAMS` | `u104` | Input validation failed |
| `ERR-INVALID-STATE` | `u107` | Operation not valid in current state |
| `ERR-LICENSE-REQUIRED` | `u108` | Caller needs a valid license to proceed |
| `status-active` | `u1` | Trademark is active |
| `status-transferred` | `u4` | Trademark has been transferred |

---

## Data Structures

### trademark-registry

Stores the core record for each registered trademark.

| Field | Type | Description |
|---|---|---|
| `owner` | `principal` | Current owner |
| `name` | `string-ascii 100` | Trademark name |
| `description` | `string-ascii 500` | Full description |
| `category` | `string-ascii 50` | Classification category |
| `registered-at-block` | `uint` | Block height at registration |
| `expires-at-block` | `uint` | Block height at expiry |
| `status` | `uint` | `status-active` or `status-transferred` |
| `usage-count` | `uint` | Total logged usage events |
| `metadata-uri` | `optional string-ascii 200` | Optional off-chain metadata URI |

### usage-log

Records each logged usage event.

| Field | Type | Description |
|---|---|---|
| `trademark-id` | `uint` | Associated trademark |
| `initiator` | `principal` | Who logged the usage |
| `activity-type` | `string-ascii 50` | Type of activity |
| `description` | `string-ascii 300` | Usage description |
| `logged-at-block` | `uint` | Block height at logging |
| `location` | `optional string-ascii 100` | Optional geographic location |
| `owner-verified` | `bool` | Whether the owner has verified this entry |
| `license-id` | `optional uint` | Associated license ID, if any |

### license-registry

Stores license agreements created by trademark owners.

| Field | Type | Description |
|---|---|---|
| `trademark-id` | `uint` | Licensed trademark |
| `licensee` | `principal` | The party receiving the license |
| `licensor` | `principal` | The trademark owner issuing the license |
| `license-type` | `string-ascii 50` | Type of license |
| `starts-at-block` | `uint` | License start block |
| `ends-at-block` | `uint` | License end block |
| `fee` | `uint` | Fee in microSTX payable on activation |
| `terms` | `string-ascii 500` | License terms |
| `is-active` | `bool` | Whether the license is currently active |

### active-licensee-registry

A lookup map for quickly checking whether a user holds a valid license for a trademark.

| Key | Value |
|---|---|
| `{ licensee, trademark-id }` | `{ license-id, starts-at-block, ends-at-block, is-valid }` |

### dispute-registry

Tracks filed disputes.

| Field | Type | Description |
|---|---|---|
| `trademark-id` | `uint` | Subject trademark |
| `complainant` | `principal` | Party filing the dispute |
| `respondent` | `principal` | Party named in the dispute |
| `description` | `string-ascii 500` | Dispute explanation |
| `status` | `string-ascii 20` | e.g. `"pending"` |
| `resolution` | `optional string-ascii 500` | Resolution text, if any |
| `filed-at-block` | `uint` | Block height at filing |

### revenue-ledger

Tracks total license fee revenue collected per trademark.

| Key | Value |
|---|---|
| `{ trademark-id }` | `{ total: uint }` |

---

## Admin Functions

These functions are restricted to the `platform-admin` principal.

### set-platform-paused

```clarity
(set-platform-paused (paused bool))
```

Pauses or resumes the platform. When paused, all state-changing public functions will return `ERR-UNAUTHORIZED`.

### set-registration-fee

```clarity
(set-registration-fee (new-fee uint))
```

Updates the registration fee (in microSTX). Must be greater than zero.

---

## Public Functions

### register-trademark

```clarity
(register-trademark
  (tm-name (string-ascii 100))
  (tm-description (string-ascii 500))
  (tm-category (string-ascii 50))
  (duration-blocks uint)
  (metadata-uri (optional (string-ascii 200)))
)
```

Registers a new trademark. The caller pays the current `registration-fee` in STX to the contract. Returns the new `trademark-id`.

- `duration-blocks` must be greater than zero.
- The expiry block is computed as `stacks-block-height + duration-blocks`.
- Creates entries in `trademark-registry`, `ownership-registry`, and `revenue-ledger`.

### log-trademark-usage

```clarity
(log-trademark-usage
  (trademark-id uint)
  (activity-type (string-ascii 50))
  (usage-description (string-ascii 300))
  (location (optional (string-ascii 100)))
)
```

Logs a usage event against an active trademark. Only the trademark owner or a principal with a currently valid license may call this. Increments `usage-count` on the trademark and the caller's entry in `usage-stats`. Returns the new `log-id`.

### create-license-agreement

```clarity
(create-license-agreement
  (trademark-id uint)
  (licensee principal)
  (license-type (string-ascii 50))
  (duration-blocks uint)
  (fee uint)
  (terms (string-ascii 500))
)
```

Creates a license agreement for a trademark. Only the trademark owner may call this. The licensee must be a different principal from the caller. Returns the new `license-id`.

- The license is created in an active state but does not transfer STX until the licensee calls `activate-license`.

### activate-license

```clarity
(activate-license (license-id uint))
```

Called by the licensee to activate their license. If the fee is greater than zero, it is transferred from the licensee to the licensor. Updates `revenue-ledger` and inserts a record in `active-licensee-registry`. Returns `true`.

- The license must not be expired or already inactive.
- The caller must be the designated licensee.

### revoke-license

```clarity
(revoke-license (license-id uint))
```

Called by the licensor (trademark owner) to revoke an active license. Marks the license inactive and removes the licensee from `active-licensee-registry`. Returns `true`.

### expire-license-if-due

```clarity
(expire-license-if-due (license-id uint))
```

Can be called by anyone. If the license's `ends-at-block` has passed, marks it inactive and removes the licensee from `active-licensee-registry`. Returns `"expired"` or `"active"`.

### transfer-trademark

```clarity
(transfer-trademark (trademark-id uint) (new-owner principal))
```

Transfers trademark ownership to `new-owner`. The new owner must be different from the caller. Updates the trademark status to `status-transferred`, removes the old ownership record, and creates a new one. Returns `true`.

### renew-trademark

```clarity
(renew-trademark (trademark-id uint) (extension-blocks uint))
```

Extends a trademark's expiry by `extension-blocks`. The caller pays the current `registration-fee`. The trademark's status is reset to `status-active`. Returns the new expiry block height.

### file-dispute

```clarity
(file-dispute
  (trademark-id uint)
  (respondent principal)
  (explanation (string-ascii 500))
)
```

Files a dispute against a respondent regarding a specific trademark. The complainant and respondent must be different principals. The trademark must exist. Returns the new `dispute-id`. The dispute is created with status `"pending"`.

### verify-usage-record

```clarity
(verify-usage-record (usage-id uint) (verified bool))
```

Allows the trademark owner to mark a usage log entry as verified or unverified. Returns the `verified` value.

---

## Read-Only Functions

| Function | Description |
|---|---|
| `get-trademark (trademark-id)` | Returns the full trademark record, or `none` |
| `get-usage-log-entry (log-id)` | Returns a usage log entry, or `none` |
| `get-license (license-id)` | Returns a license record, or `none` |
| `check-user-license (trademark-id, user)` | Returns `true` if the user has a currently valid license |
| `get-licensee-record (user, trademark-id)` | Returns the active licensee registry entry, or `none` |
| `get-trademark-usage-count (trademark-id)` | Returns the usage count as `(some uint)`, or `none` |
| `get-user-usage-count (trademark-id, user)` | Returns the number of times a user has logged usage |
| `get-trademark-revenue (trademark-id)` | Returns total license fee revenue collected for the trademark |
| `get-dispute (dispute-id)` | Returns the dispute record, or `none` |
| `get-registration-fee` | Returns the current registration fee in microSTX |
| `get-next-trademark-id` | Returns the next trademark ID to be assigned |
| `check-ownership (trademark-id, owner)` | Returns `true` if the principal owns the trademark |
| `get-platform-paused` | Returns whether the platform is currently paused |
| `get-platform-stats` | Returns aggregate counts for trademarks, usage logs, licenses, disputes, fee, and paused state |

---

## Access Control

| Action | Who Can Perform It |
|---|---|
| Pause / resume platform | Admin only |
| Set registration fee | Admin only |
| Register trademark | Any principal (fee required) |
| Log trademark usage | Owner or active licensee |
| Create license agreement | Trademark owner only |
| Activate license | Designated licensee only |
| Revoke license | Licensor (trademark owner) only |
| Expire license | Any principal (permissionless) |
| Transfer trademark | Current owner only |
| Renew trademark | Current owner only (fee required) |
| File dispute | Any principal (not against themselves) |
| Verify usage record | Trademark owner only |

---

## Fee Model

- A `registration-fee` (in microSTX) is charged at registration and at renewal. Fees are transferred to the contract itself (`as-contract tx-sender`).
- License fees are defined per agreement and transferred directly from licensee to licensor at activation time. Fee amounts are also recorded in the `revenue-ledger` for the associated trademark.
- The registration fee defaults to `u1000000` (1 STX) and can be updated by the admin.

---

## Block-Height Validity

All time-based logic uses Stacks block height rather than wall-clock time.

- A trademark is considered active if its status is `status-active` and `stacks-block-height < expires-at-block`.
- A license is considered valid if `is-valid` is `true`, `stacks-block-height >= starts-at-block`, and `stacks-block-height <= ends-at-block`.
- Expiry is not enforced automatically on-chain; callers must invoke `expire-license-if-due` to clean up stale licenses, or the validity checks in `has-valid-license` will naturally exclude expired ones.