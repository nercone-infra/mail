require ["vnd.dovecot.pipe", "copy", "imapsieve", "environment", "variables"];

# Deleting a message from Junk (moving it to Trash) is not a ham report.
if environment :matches "imap.mailbox" "*" {
    set "mailbox" "${1}";
}
if string "${mailbox}" "Trash" {
    stop;
}

pipe :copy "learn-ham.sh";
