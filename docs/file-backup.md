# File backup

Every night at 2am (Brussels), `FileBackupJob` copies the uploaded files (Active Storage) to an S3-compatible bucket outside the server. The database has its own backup, at 3am, set up in Coolify.

- Only the files the backup does not hold yet are sent, under `my-semisto-files/`. A copy cut short is sent again.
- A file deleted from the app stays in the backup for 35 days, longer than the database backups (30 days), then it is erased.
- If more than a quarter of the backup has no matching record, the database looks like the wrong one: nothing is erased and the job fails.
- Sentry alerts when a file could not be copied, and when a day goes by without a finished backup.

## Settings

| Variable | Role |
|---|---|
| `BACKUP_S3_ENDPOINT` | Address of the S3-compatible service |
| `BACKUP_S3_BUCKET` | Bucket name |
| `BACKUP_S3_REGION` | `us-east-1` by default |
| `BACKUP_S3_ACCESS_KEY_ID`, `BACKUP_S3_SECRET_ACCESS_KEY` | The key pair |

While one of them is missing, the job does nothing.

## Commands

- `bin/rails file_backup:run`: run the copy now.
- `bin/rails file_backup:check`: read back 20 copies picked at random and verify them (`SAMPLE=200` for more).
- `bin/rails file_backup:restore`: bring back the files missing from the app's storage.

## After losing the server

1. Restore the latest database backup.
2. Set the variables above on the new app and start it with an empty storage volume.
3. Run `bin/rails file_backup:restore`, then `bin/rails file_backup:run`, which should report no failure.
