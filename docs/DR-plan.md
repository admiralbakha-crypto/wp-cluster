# План аварийного восстановления

## Что должно храниться вне серверов

1. Этот репозиторий (GitHub).
2. `secrets.env` (копия на хосте, в git не кладётся).
3. `backups/` (обновляется `./backup-pull.sh`).
4. `cache/` (необязательно, ускоряет восстановление).

Потеря данных (RPO): всё, что появилось после последнего `./backup-pull.sh`.
Если db-slave цел, свежий бэкап можно снять прямо перед восстановлением.
Время восстановления (RTO): `deploy.sh` печатает его в конце.

## Сценарий 1. Потеряны все серверы

1. Получить 4 чистые ВМ с теми же IP (откат на снимки `clean`):

       for vm in p-web p-db-master p-db-slave p-monitoring; do
         VBoxManage controlvm $vm poweroff 2>/dev/null; sleep 2
         VBoxManage snapshot $vm restore clean
         VBoxManage startvm $vm --type headless
       done

2. Если хост тоже новый: `git clone` репозитория, вернуть в него
   `secrets.env` и `backups/`.
3. `./deploy.sh all --restore`
4. `./check.sh`, открыть сайт и убедиться, что записи на месте.

Если IP новые, поменять их в `config.env` (адрес сайта подставится сам).

## Сценарий 2. Потерян только db-master

1. На db-slave остановить репликацию: `sudo mysql -e 'STOP REPLICA'`
2. `./backup-pull.sh` (бэкап с самыми свежими данными)
3. Откатить ВМ db-master на снимок `clean` (или создать новую с тем же IP).
4. `./deploy.sh db-master --restore`
5. `./deploy.sh db-slave` (сам сделает страховочный бэкап и перельёт базу)

Если SSH ругается на изменившийся ключ хоста: `ssh-keygen -R <IP>`.

## Сценарий 3. Потерян db-slave

Чистая ВМ, затем `./deploy.sh db-slave`. Копия берётся с master.

## Сценарий 4. Потерян web

Чистая ВМ, затем `./deploy.sh web --restore`.

## Сценарий 5. Потерян monitoring

Чистая ВМ, затем `./deploy.sh monitoring`.

## Быстрое переключение на slave (пока нет нового master)

На db-slave:

    sudo mysql -e "STOP REPLICA; RESET REPLICA ALL; SET GLOBAL super_read_only=OFF; SET GLOBAL read_only=OFF;"

В `config.env` указать `DB_MASTER_IP` равным адресу slave и выполнить
`./deploy.sh web`. Это временный режим без репликации: после перезагрузки
MySQL slave снова станет read-only.
