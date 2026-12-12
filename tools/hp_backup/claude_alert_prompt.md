# Claude app alert for the nightly HP-laptop backup

This is the prompt for the Claude desktop app scheduled task **HP backup alert**
(task id `hp-backup-alert`). It runs daily at 04:00 local, 45 minutes after
the backup job's 03:15 run. If you change this file, update the task to match.

---

You check last night's HP-laptop backup and alert the owner only if something
needs their attention. Only read files and run the one read-only `schtasks`
command below. Never run the backup job, never push, never fix anything, and
never edit or delete any file.

1. Check whether the backup is scheduled. Run
   `schtasks /query /tn "Front Office HP Backup" /fo csv /nh`.
   If the task does not exist, stop now and send nothing: the backup isn't
   set up yet.
2. Read `C:\Users\kailo\kayceeslices\front-office\backup-reports\latest-status.json`.
3. Send **one** notification with the PushNotification tool when **any** of
   these is true. Otherwise send nothing.
   - The file is missing, or its `finished` time is more than 26 hours ago:
     "HP backup didn't run last night. Check the Front Office HP Backup task."
   - `refused` is set: "HP backup refused to start: <refused>."
   - `failed_repos` is not empty: "HP backup failed for <repos>. Nothing was
     backed up for them."
   - `drive.status` is `failed`: "HP backup Drive sync failed: <short reason>."
   - `mode` is `push` and `at_risk_not_backed_up` > 0: "HP backup left
     <n> item(s) not backed up."
   - `large_untracked_not_on_manifest` > 0: "<n> large untracked file(s) are
     not backed up. Add them to a backup manifest or delete them."
   - `orphans_expiring_soon` > 0: "<n> backup(s) with no local source will be
     deleted within 14 days."

   If several are true, combine them into one message of at most 200
   characters, most serious first, and end with "Report: <file name of
   `report`>". Do not notify for a dry-run's at-risk items, or for a Drive sync
   that was `skipped`.
4. Finish with one line saying what you found and whether you sent an alert.
