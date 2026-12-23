# Automatic backups

**Status:** postponed on 2026-12-24. Nothing of this is built.

**Why:** the only backups are made by hand, on the same disk as Muse. Note text is encrypted, so a
database copy without its key cannot be read either.

**Goals:** a disk failure costs at most one day. A restore works on a new machine, with one command,
from one file and one password. The owner hears about it when backups stop.

**Not included:** a backup page in Muse, several destinations at once, point-in-time recovery, the
search index (Muse rebuilds it from the notes).

**What happens**
- Every night at 03:00, or at the next start if the server was off, a script saves one file:
  database, `.env`, the pgsodium key and the Android signing key when present.
- The file is locked with gpg (AES-256) before it leaves the server. File names hold only the date.
- Kept: 30 daily and 12 monthly, on the server and in the second place. Old files are removed only
  after the new one has been uploaded.
- Every Sunday the newest file *from the second place* is restored into a temporary database. The
  test passes if every table has the saved number of rows and one note can be decrypted.
- Each step writes its result to a `backup_status` table. `GET /api/backup` gives it to the phone.
  No good backup for 2 days, or no passed test for 15, shows in the morning summary.
- `restore.sh <file>` asks for the password, refuses to overwrite a database that has notes unless
  told to, and puts everything back.

**The password** is made at setup and shown once, in the owner's own terminal, to be stored in a
password manager. The server keeps a copy (mode 600) to lock each file.

**Approaches for the second place**
- **Private GitHub repository, separate from the code (proposed).** The server gets a key that can
  write to that repository only. No sign-in, nothing expires. Each night replaces the single commit,
  so removed files do not pile up in the history. Limit: 100 MB per file; today it is about 0.5 MB.
- **Google Drive.** rclone's shared Google sign-in stops working during 2026, so the owner must
  create a Google Cloud project and publish it. Left in test mode, the sign-in expires every 7 days.
- **Another PC or a USB drive.** Only when the PC is on; or lost together with the server.

**Lives in** `docker/backup/` (backup, restore, test) with a systemd timer. The README explains it
for other people, who can point it at any git remote or turn the second place off.
