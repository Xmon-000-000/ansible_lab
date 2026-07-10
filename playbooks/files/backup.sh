#/bin/bash

rm /tmp/backup.tar 2>/dev/null || true
rm /tmp/backup_fin.txt
tar -cvf /tmp/backup.tar /usr/local/* && echo "Fin" > /tmp/backup_fin.txt