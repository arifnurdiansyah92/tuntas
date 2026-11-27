#!/usr/bin/env bash

# Description: Install and manage a Tuntas installation.
# OS: Ubuntu 20.04 LTS, 22.04 LTS, 24.04 LTS
# Script Version: 3.6.0
# Run this script as root

set -eu -o errexit -o pipefail -o noclobber -o nounset

# -allow a command to fail with !’s side effect on errexit
# -use return value from ${PIPESTATUS[0]}, because ! hosed $?
! getopt --test > /dev/null
if [[ ${PIPESTATUS[0]} -ne 4 ]]; then
    echo '`getopt --test` failed in this environment.'
    exit 1
fi

# Global variables
# option --output/-o requires 1 argument
LONGOPTS=console,debug,help,install,Install:,logs:,restart,ssl,upgrade,Upgrade:,webserver,version,web-only,worker-only,convert:
OPTIONS=cdhiI:l:rsuU:wvWK
CWCTL_VERSION="3.6.0"
pg_pass=$(head /dev/urandom | tr -dc A-Za-z0-9 | head -c 15 ; echo '')
TUNTAS_HUB_URL="https://hub.2.chatwoot.com/events"

# Git repository and release branch to install/upgrade from. Override these
# environment variables for forks or internal mirrors (e.g. air-gapped installs).
TUNTAS_REPO_URL="${TUNTAS_REPO_URL:-https://github.com/arifnurdiansyah92/tuntas.git}"
TUNTAS_BRANCH="${TUNTAS_BRANCH:-tuntas}"
# Base URL serving raw repository files as $TUNTAS_RAW_URL/<branch>/<path>, used
# for version lookups before install and for cwctl self-update. Derived from a
# github.com TUNTAS_REPO_URL; when empty, these lookups are skipped.
if [[ -z "${TUNTAS_RAW_URL:-}" && "$TUNTAS_REPO_URL" =~ ^https://github\.com/([^/]+)/([^/]+)/?$ ]]; then
  TUNTAS_RAW_URL="https://raw.githubusercontent.com/${BASH_REMATCH[1]}/${BASH_REMATCH[2]%.git}"
fi
TUNTAS_RAW_URL="${TUNTAS_RAW_URL:-}"
TUNTAS_RAW_URL="${TUNTAS_RAW_URL%/}"

# if user does not specify an option
if [ "$#" -eq 0 ]; then
  echo "No options specified. Use --help to learn more."
  exit 1
fi

# -regarding ! and PIPESTATUS see above
# -temporarily store output to be able to check for errors
# -activate quoting/enhanced mode (e.g. by writing out “--options”)
# -pass arguments only via   -- "$@"   to separate them correctly
! PARSED=$(getopt --options=$OPTIONS --longoptions=$LONGOPTS --name "$0" -- "$@")
if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
    # e.g. return value is 1
    #  then getopt has complained about wrong arguments to stdout
    exit 2
fi
# read getopt’s output this way to handle the quoting right:
eval set -- "$PARSED"

c=n d=n h=n i=n I=n l=n r=n s=n u=n U=n w=n v=n W=n K=n C=n BRANCH="$TUNTAS_BRANCH" SERVICE=web DEPLOYMENT_TYPE=full CONVERT_TO=""
# Iterate options in order and nicely split until we see --
while true; do
    case "$1" in
        -c|--console)
            c=y
            break
            ;;
        -d|--debug)
            d=y
            shift
            ;;
        -h|--help)
            h=y
            break
            ;;
        -i|--install)
            i=y
            BRANCH="$TUNTAS_BRANCH"
            break
            ;;
       -I|--Install)
            I=y
            BRANCH="$2"
            break
            ;;
        -l|--logs)
            l=y
            SERVICE="$2"
            break
            ;;
        -r|--restart)
            r=y
            break
            ;;
        -s|--ssl)
            s=y
            shift
            ;;
        -u|--upgrade)
            u=y
            BRANCH="$TUNTAS_BRANCH"
            break
            ;;
        -U|--Upgrade)
            U=y
            BRANCH="$2"
            break
            ;;
        -w|--webserver)
            w=y
            shift
            ;;
        -v|--version)
            v=y
            shift
            ;;
        -W|--web-only)
            W=y
            DEPLOYMENT_TYPE=web
            shift
            ;;
        -K|--worker-only)
            K=y
            DEPLOYMENT_TYPE=worker
            shift
            ;;
        --convert)
            C=y
            CONVERT_TO="$2"
            case "$CONVERT_TO" in
                web)
                    DEPLOYMENT_TYPE=web
                    ;;
                worker)
                    DEPLOYMENT_TYPE=worker
                    ;;
                full)
                    DEPLOYMENT_TYPE=full
                    ;;
                *)
                    echo "Invalid conversion type. Use: web, worker, or full"
                    exit 3
                    ;;
            esac
            shift 2
            ;;
        --)
            shift
            break
            ;;
        *)
            echo "Invalid option(s) specified. Use help(-h) to learn more."
            exit 3
            ;;
    esac
done

# log if debug flag set
if [ "$d" == "y" ]; then
  echo "console: $c, debug: $d, help: $h, install: $i, Install: $I, BRANCH: $BRANCH, \
  logs: $l, SERVICE: $SERVICE, ssl: $s, upgrade: $u, Upgrade: $U, webserver: $w, web-only: $W, worker-only: $K, convert: $C, convert-to: $CONVERT_TO, deployment-type: $DEPLOYMENT_TYPE"
fi

# exit if script is not run as root
if [ "$(id -u)" -ne 0 ]; then
  echo 'This needs to be run as root.' >&2
  exit 1
fi

trap exit_handler EXIT

##############################################################################
# Invoked upon EXIT signal from bash
# Upon non-zero exit, notifies the user to check log file.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function exit_handler() {
  if [ "$?" -ne 0 ] && [ "$u" == "n" ]; then
   echo -en "\nSome error has occured. Check '/var/log/tuntas-setup.log' for details.\n"
   exit 1
  fi
}

##############################################################################
# Read user input related to domain setup
# Globals:
#   domain_name
#   le_email
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_domain_info() {
  read -rp 'Enter the domain/subdomain for Tuntas (e.g., tuntas.domain.com): ' domain_name
  read -rp 'Enter an email address for LetsEncrypt to send reminders when your SSL certificate is up for renewal: ' le_email
  cat << EOF

This script will generate SSL certificates via LetsEncrypt and
serve Tuntas at https://$domain_name.
Proceed further once you have pointed your DNS to the IP of the instance.

EOF
  read -rp 'Do you wish to proceed? (yes or no): ' exit_true
  if [ "$exit_true" == "no" ]; then
    exit 1
  fi
}

##############################################################################
# Install common dependencies
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function install_dependencies() {
  apt-get update && apt-get upgrade -y
  apt-get install -y curl
  curl -fsSL https://packages.redis.io/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
  echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/redis.list
  mkdir -p /etc/apt/keyrings
  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | sudo gpg --dearmor --yes -o /etc/apt/keyrings/nodesource.gpg
  NODE_MAJOR=24
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_$NODE_MAJOR.x nodistro main" | sudo tee /etc/apt/sources.list.d/nodesource.list
  echo "deb http://apt.postgresql.org/pub/repos/apt/ $(lsb_release -cs)-pgdg 16" > /etc/apt/sources.list.d/pgdg.list
  wget --quiet -O - https://www.postgresql.org/media/keys/ACCC4CF8.asc | sudo apt-key add -


  apt-get update

  apt-get install -y \
      git software-properties-common ca-certificates imagemagick libpq-dev \
      libxml2-dev libxslt1-dev file g++ gcc autoconf build-essential \
      libssl-dev libyaml-dev libreadline-dev gnupg2 \
      postgresql-client-16 redis-tools \
      nodejs patch ruby-dev zlib1g-dev liblzma-dev \
      libgmp-dev libncurses5-dev libffi-dev libgdbm6 libgdbm-dev sudo \
      libvips python3-pip
  npm install -g pnpm
}

##############################################################################
# Install postgres and redis
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function install_databases() {
  apt-get install -y postgresql-16 postgresql-16-pgvector postgresql-contrib redis-server
}

##############################################################################
# Install nginx and cerbot for LetsEncrypt
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function install_webserver() {
  apt-get install -y nginx nginx-full certbot python3-certbot-nginx
}

##############################################################################
# Create tuntas linux user
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function create_cw_user() {
  if ! id -u "tuntas"; then
    adduser --disabled-password --gecos "" tuntas
  fi
}

##############################################################################
# Install rvm(ruby version manager)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function configure_rvm() {
  create_cw_user

  gpg --keyserver hkp://keyserver.ubuntu.com --recv-keys 409B6B1796C275462A1703113804BB82D39DC0E3 7D2BAF1CF37B13E2069D6956105BD0E739499BDB
  gpg2 --keyserver hkp://keyserver.ubuntu.com --recv-keys 409B6B1796C275462A1703113804BB82D39DC0E3 7D2BAF1CF37B13E2069D6956105BD0E739499BDB
  curl -sSL https://get.rvm.io | bash -s stable
  adduser tuntas rvm
}

##############################################################################
# Save the pgpass used to setup postgres
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function save_pgpass() {
  mkdir -p /opt/tuntas/config
  file="/opt/tuntas/config/.pg_pass"
  if ! test -f "$file"; then
    echo $pg_pass > /opt/tuntas/config/.pg_pass
  fi
}

##############################################################################
# Get the pgpass used to setup postgres if installation fails midway
# and needs to be re-run
# Globals:
#   pg_pass
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_pgpass() {
  file="/opt/tuntas/config/.pg_pass"
  if test -f "$file"; then
    pg_pass=$(cat $file)
  fi

}

##############################################################################
# Configure postgres to create tuntas db user.
# Enable postgres and redis systemd services.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function configure_db() {
  save_pgpass
  get_pgpass
  sudo -i -u postgres psql << EOF
    \set pass `echo $pg_pass`
    CREATE USER tuntas CREATEDB;
    ALTER USER tuntas PASSWORD :'pass';
    ALTER ROLE tuntas SUPERUSER;
    UPDATE pg_database SET datistemplate = FALSE WHERE datname = 'template1';
    DROP DATABASE template1;
    CREATE DATABASE template1 WITH TEMPLATE = template0 ENCODING = 'UNICODE';
    UPDATE pg_database SET datistemplate = TRUE WHERE datname = 'template1';
    \c template1
    VACUUM FREEZE;
EOF

  systemctl enable redis-server.service
  systemctl enable postgresql
}

##############################################################################
# Install Tuntas
# This includes setting up ruby, cloning repo and installing dependencies.
# Globals:
#   pg_pass
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function setup_tuntas() {
  local secret=$(head /dev/urandom | tr -dc A-Za-z0-9 | head -c 63 ; echo '')
  local RAILS_ENV=production
  get_pgpass

  sudo -i -u tuntas << EOF
  rvm --version
  rvm autolibs disable
  rvm install "ruby-3.4.4"
  rvm use 3.4.4 --default

  git clone "$TUNTAS_REPO_URL" tuntas
  cd tuntas
  git checkout "$BRANCH"
  bundle
  pnpm i

  cp .env.example .env
  sed -i -e "/SECRET_KEY_BASE/ s/=.*/=$secret/" .env
  sed -i -e '/REDIS_URL/ s/=.*/=redis:\/\/localhost:6379/' .env
  sed -i -e '/POSTGRES_HOST/ s/=.*/=localhost/' .env
  sed -i -e '/POSTGRES_USERNAME/ s/=.*/=tuntas/' .env
  sed -i -e "/POSTGRES_PASSWORD/ s/=.*/=$pg_pass/" .env
  sed -i -e '/RAILS_ENV/ s/=.*/=$RAILS_ENV/' .env
  echo -en "\nINSTALLATION_ENV=linux_script" >> ".env"

  rake assets:precompile RAILS_ENV=production NODE_OPTIONS="--max-old-space-size=4096 --openssl-legacy-provider"
EOF
}

##############################################################################
# Run database migrations.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function run_db_migrations(){
  sudo -i -u tuntas << EOF
  cd tuntas
  RAILS_ENV=production POSTGRES_STATEMENT_TIMEOUT=600s bundle exec rails db:tuntas_prepare
EOF
}

##############################################################################
# Setup Tuntas systemd services and cwctl CLI
# Globals:
#   DEPLOYMENT_TYPE
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function configure_systemd_services() {
  # Check if this is a conversion from existing deployment
  local existing_full_deployment=false
  if [ -f "/etc/systemd/system/tuntas.target" ]; then
    existing_full_deployment=true
  fi

  if [ "$DEPLOYMENT_TYPE" == "web" ]; then
    echo "Setting up web-only deployment"

    # Stop and disable existing services if converting
    if [ "$existing_full_deployment" = true ]; then
      echo "Converting from full deployment to web-only"
      systemctl stop tuntas.target || true
      systemctl disable tuntas.target || true
      systemctl stop tuntas-worker.1.service || true
      systemctl disable tuntas-worker.1.service || true
    fi

    # Stop and disable worker target if converting from worker-only
    if [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
      echo "Converting from worker-only to web-only"
      systemctl stop tuntas-worker.target || true
      systemctl disable tuntas-worker.target || true
    fi

    cp /home/tuntas/tuntas/deployment/tuntas-web.1.service /etc/systemd/system/tuntas-web.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-web.target /etc/systemd/system/tuntas-web.target

    systemctl daemon-reload
    systemctl enable tuntas-web.target
    systemctl start tuntas-web.target

  elif [ "$DEPLOYMENT_TYPE" == "worker" ]; then
    echo "Setting up worker-only deployment"

    # Stop and disable existing services if converting
    if [ "$existing_full_deployment" = true ]; then
      echo "Converting from full deployment to worker-only"
      systemctl stop tuntas.target || true
      systemctl disable tuntas.target || true
      systemctl stop tuntas-web.1.service || true
      systemctl disable tuntas-web.1.service || true
    fi

    # Stop and disable web target if converting from web-only
    if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
      echo "Converting from web-only to worker-only"
      systemctl stop tuntas-web.target || true
      systemctl disable tuntas-web.target || true
    fi

    cp /home/tuntas/tuntas/deployment/tuntas-worker.1.service /etc/systemd/system/tuntas-worker.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-worker.target /etc/systemd/system/tuntas-worker.target

    systemctl daemon-reload
    systemctl enable tuntas-worker.target
    systemctl start tuntas-worker.target

  else
    echo "Setting up full deployment (web + worker)"

    # Stop existing specialized deployments if converting back to full
    if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
      echo "Converting from web-only to full deployment"
      systemctl stop tuntas-web.target || true
      systemctl disable tuntas-web.target || true
    fi
    if [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
      echo "Converting from worker-only to full deployment"
      systemctl stop tuntas-worker.target || true
      systemctl disable tuntas-worker.target || true
    fi

    cp /home/tuntas/tuntas/deployment/tuntas-web.1.service /etc/systemd/system/tuntas-web.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-worker.1.service /etc/systemd/system/tuntas-worker.1.service
    cp /home/tuntas/tuntas/deployment/tuntas.target /etc/systemd/system/tuntas.target

    systemctl daemon-reload
    systemctl enable tuntas.target
    systemctl start tuntas.target
  fi

  cp /home/tuntas/tuntas/deployment/tuntas /etc/sudoers.d/tuntas
  cp /home/tuntas/tuntas/deployment/setup_20.04.sh /usr/local/bin/cwctl
  chmod +x /usr/local/bin/cwctl
}

##############################################################################
# Fetch and install SSL certificates from LetsEncrypt
# Modify the nginx config and restart nginx.
# Also modifies FRONTEND_URL in .env file.
# Globals:
#   None
# Arguments:
#   domain_name
#   le_email
# Outputs:
#   None
##############################################################################
function setup_ssl() {
  if [ "$d" == "y" ]; then
    echo "debug: setting up ssl"
    echo "debug: domain: $domain_name"
    echo "debug: letsencrypt email: $le_email"
  fi
  curl https://ssl-config.mozilla.org/ffdhe4096.txt >> /etc/ssl/dhparam
  cp /home/tuntas/tuntas/deployment/nginx_tuntas.conf /etc/nginx/sites-available/nginx_tuntas.conf
  certbot certonly --non-interactive --agree-tos --nginx -m "$le_email" -d "$domain_name"
  sed -i "s/tuntas.domain.com/$domain_name/g" /etc/nginx/sites-available/nginx_tuntas.conf
  ln -s /etc/nginx/sites-available/nginx_tuntas.conf /etc/nginx/sites-enabled/nginx_tuntas.conf
  systemctl restart nginx
  sudo -i -u tuntas << EOF
  cd tuntas
  sed -i "s/http:\/\/0.0.0.0:3000/https:\/\/$domain_name/g" .env
EOF

  # Restart the appropriate tuntas target
  if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
    systemctl restart tuntas-web.target
  elif [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
    systemctl restart tuntas-worker.target
  else
    systemctl restart tuntas.target
  fi
}

##############################################################################
# Setup logging
# Globals:
#   LOG_FILE
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function setup_logging() {
  touch /var/log/tuntas-setup.log
  LOG_FILE="/var/log/tuntas-setup.log"
}

function ssl_success_message() {
    cat << EOF

***************************************************************************
Woot! Woot!! Tuntas server installation is complete.
The server will be accessible at https://$domain_name

Docs and issues: https://github.com/arifnurdiansyah92/tuntas
***************************************************************************

EOF
}

function cwctl_message() {
  echo $'\U0001F680 Try out the all new Tuntas CLI tool to manage your installation.'
  echo $'\U0001F680 Type "cwctl --help" to learn more.'
}


##############################################################################
# Get the Tuntas version (config/app.yml) of BRANCH: from the remote branch via
# the existing checkout, or from TUNTAS_RAW_URL before the repo is cloned.
# Falls back to "unknown" if it cannot be determined.
# Globals:
#   BRANCH
#   TUNTAS_RAW_URL
#   CW_VERSION
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_cw_version() {
  local app_yml=""
  if [ -d /home/tuntas/tuntas/.git ]; then
    app_yml=$(sudo -i -u tuntas << EOF
  cd tuntas
  git fetch --quiet origin "$BRANCH" && git show FETCH_HEAD:config/app.yml
EOF
) || app_yml=""
  elif [ -n "$TUNTAS_RAW_URL" ]; then
    app_yml=$(curl -fsSL "$TUNTAS_RAW_URL/$BRANCH/config/app.yml") || app_yml=""
  fi
  CW_VERSION=$(sed -n -E "/^[[:space:]]*version:/{s/^[[:space:]]*version:[[:space:]]*['\"]?([^'\"[:space:]]+).*/\1/p;q;}" <<< "$app_yml")
  CW_VERSION="${CW_VERSION:-unknown}"
}

##############################################################################
# This function handles the installation(-i/--install)
# Globals:
#   configure_webserver
#   install_pg_redis
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function install() {
  get_cw_version
  cat << EOF

***************************************************************************
              Tuntas Installation (v$CW_VERSION)
***************************************************************************

For more verbose logs, open up a second terminal and follow along using,
'tail -f /var/log/tuntas-setup.log'.

EOF

  sleep 3
  read -rp 'Would you like to configure a domain and SSL for Tuntas?(yes or no): ' configure_webserver

  if [ "$configure_webserver" == "yes" ]; then
    get_domain_info
  fi

  echo -en "\n"
  read -rp 'Would you like to install Postgres and Redis? (Answer no if you plan to use external services)(yes or no): ' install_pg_redis

  echo -en "\n➥ 1/9 Installing dependencies. This takes a while.\n"
  install_dependencies &>> "${LOG_FILE}"

  if [ "$install_pg_redis" != "no" ]; then
    echo "➥ 2/9 Installing databases."
    install_databases &>> "${LOG_FILE}"
  else
    echo "➥ 2/9 Skipping Postgres and Redis installation."
  fi

  if [ "$configure_webserver" == "yes" ]; then
    echo "➥ 3/9 Installing webserver."
    install_webserver &>> "${LOG_FILE}"
  else
    echo "➥ 3/9 Skipping webserver installation."
  fi

  echo "➥ 4/9 Setting up Ruby"
  configure_rvm &>> "${LOG_FILE}"

  if [ "$install_pg_redis" != "no" ]; then
    echo "➥ 5/9 Setting up the database."
    configure_db &>> "${LOG_FILE}"
  else
    echo "➥ 5/9 Skipping database setup."
  fi

  echo "➥ 6/9 Installing Tuntas. This takes a long while."
  setup_tuntas &>> "${LOG_FILE}"

  if [ "$install_pg_redis" != "no" ]; then
    echo "➥ 7/9 Running database migrations."
    run_db_migrations &>> "${LOG_FILE}"
  else
    echo "➥ 7/9 Skipping database migrations."
  fi

  echo "➥ 8/9 Setting up systemd services."
  configure_systemd_services &>> "${LOG_FILE}"

  public_ip=$(curl http://checkip.amazonaws.com -s)

  if [ "$configure_webserver" != "yes" ]
  then
    cat << EOF
➥ 9/9 Skipping SSL/TLS setup.

***************************************************************************
Woot! Woot!! Tuntas server installation is complete.
The server will be accessible at http://$public_ip:3000

To configure a domain and SSL certificate, run 'cwctl --ssl'. See also
https://github.com/arifnurdiansyah92/tuntas/blob/tuntas/docs/deployment-guide.md

Docs and issues: https://github.com/arifnurdiansyah92/tuntas
***************************************************************************

EOF
  cwctl_message
  else
    echo "➥ 9/9 Setting up SSL/TLS."
    setup_ssl &>> "${LOG_FILE}"
    ssl_success_message
    cwctl_message
  fi

  if [ "$install_pg_redis" == "no" ]
  then
cat <<EOF

***************************************************************************
The database migrations had not run as Postgres and Redis were not installed
as part of the installation process. After modifying the environment
variables (in the .env file) with your external database credentials, run
the database migrations using the below command.
'RAILS_ENV=production POSTGRES_STATEMENT_TIMEOUT=600s bundle exec rails db:tuntas_prepare'.
***************************************************************************

EOF
  cwctl_message
  fi

exit 0

}

##############################################################################
# Access ruby console (-c/--console)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_console() {
  sudo -i -u tuntas bash -c " cd tuntas && RAILS_ENV=production bundle exec rails c"
}

##############################################################################
# Prints the help message (-c/--console)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function help() {

  cat <<EOF
Usage: cwctl [OPTION]...
Install and manage your Tuntas installation.

Example: cwctl -i
Example: cwctl -i --web-only     (for web server ASG)
Example: cwctl -i --worker-only  (for worker ASG)
Example: cwctl --convert web     (convert existing to web-only)
Example: cwctl --convert worker  (convert existing to worker-only)
Example: cwctl --convert full    (convert back to full deployment)
Example: cwctl --upgrade         (upgrade to the latest $TUNTAS_BRANCH branch)
Example: cwctl -U my-branch      (upgrade to my-branch branch)
Example: cwctl -l web
Example: cwctl --logs worker
Example: cwctl -c

Installation/Upgrade:
  -i, --install             Install the latest stable version of Tuntas
  -I BRANCH                 Install Tuntas from a git branch
  -u, --upgrade             Upgrade Tuntas to the latest stable version
  -U BRANCH                 Upgrade Tuntas from a git branch (EXPERIMENTAL)
  -s, --ssl                 Fetch and install SSL certificates using LetsEncrypt
  -w, --webserver           Install and configure Nginx webserver with SSL
  -W, --web-only            Install only the web server (for ASG deployment)
  -K, --worker-only         Install only the background worker (for ASG deployment)
      --convert TYPE        Convert existing deployment (TYPE: web, worker, full)

Management:
  -c, --console             Open ruby console
  -l, --logs                View logs from Tuntas. Supported values include web/worker.
  -r, --restart             Restart Tuntas server

Miscellaneous:
  -d, --debug               Show debug messages
  -v, --version             Display version information
  -h, --help                Display this help text

Environment:
  TUNTAS_REPO_URL           Git repository to install from
  TUNTAS_BRANCH             Release branch used by -i/-u (default: tuntas)
  TUNTAS_RAW_URL            Raw file base URL for version/self-update checks
  ENABLE_HUB_TELEMETRY      Set to true to send cwctl usage events to the hub

Exit status:
Returns 0 if successful; non-zero otherwise.

Report bugs at https://github.com/arifnurdiansyah92/tuntas/issues
Get help, https://github.com/arifnurdiansyah92/tuntas/blob/tuntas/docs/deployment-guide.md

EOF
}

##############################################################################
# Get Tuntas web/worker logs (-l/--logs)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_logs() {
  if [ "$SERVICE" == "worker" ]; then
    journalctl -u tuntas-worker.1.service -f
  fi
  if [ "$SERVICE" == "web" ]; then
    journalctl -u tuntas-web.1.service -f
  fi
}

##############################################################################
# Setup SSL (-s/--ssl)
# Installs nginx if not available.
# Globals:
#   domain_name
#   le_email
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function ssl() {
   if [ "$d" == "y" ]; then
     echo "Setting up ssl"
   fi
   get_domain_info
   if ! systemctl -q is-active nginx; then
    install_webserver
   fi
   setup_ssl
   ssl_success_message
}

##############################################################################
# Abort upgrade if custom code changes detected(-u/--upgrade)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function upgrade_prereq() {
  sudo -i -u tuntas << "EOF"
  cd tuntas
  git update-index --refresh
  git diff-index --quiet HEAD --
  if [ "$?" -eq 1 ]; then
    echo "Custom code changes detected. Aborting update."
    echo "Please proceed to update manually."
    exit 1
  fi
EOF
}

##############################################################################
# Update redis to v7+ for Rails 7 support(-u/--upgrade)
# and install libvips for image processing support in Rails 7
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function upgrade_redis() {

  echo "Checking Redis availability..."

  # Check if Redis is installed
  if ! command -v redis-server &> /dev/null; then
    echo "Redis is not installed. Skipping Redis upgrade."
    return
  fi

  echo "Checking Redis version..."

  # Get current Redis version
  current_version=$(redis-server --version | awk -F 'v=' '{print $2}' | awk '{print $1}')

  # Parse major version number
  major_version=$(echo "$current_version" | cut -d. -f1)

  if [ "$major_version" -ge 7 ]; then
    echo "Redis is already version $current_version (>= 7). Skipping Redis upgrade."
    return
  fi

  echo "Upgrading Redis to v7+ for Rails 7 support(Tuntas v2.17+)"

  curl -fsSL https://packages.redis.io/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
  echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/redis.list
  apt-get update -y
  apt-get upgrade redis-server -y
  apt-get install libvips -y
}


##############################################################################
# Update nodejs to v20+
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function upgrade_node() {
  echo "Checking Node.js version..."

  # Get current Node.js version
  current_version=$(node --version | cut -c 2-)

  # Parse major version number
  major_version=$(echo "$current_version" | cut -d. -f1)

  if [ "$major_version" -ge 24 ]; then
    echo "Node.js is already version $current_version (>= 24.x). Skipping Node.js upgrade."
    return
  fi

  echo "Upgrading Node.js version to v24.x"
  mkdir -p /etc/apt/keyrings
  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | sudo gpg --dearmor --yes -o /etc/apt/keyrings/nodesource.gpg
  NODE_MAJOR=24
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_$NODE_MAJOR.x nodistro main" | sudo tee /etc/apt/sources.list.d/nodesource.list

  apt-get update
  apt-get install nodejs -y

}

##############################################################################
# Install pnpm - this replaces yarn starting from Tuntas 4.0
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function get_pnpm() {
  # if pnpm is already installed, return
  if command -v pnpm &> /dev/null; then
    echo "pnpm is already installed. Skipping installation."
    return
  fi
  echo "pnpm is not installed. Installing pnpm..."
  npm install -g pnpm
  echo "Cleaning up existing node_modules directory..."
  sudo -i -u tuntas << "EOF"
  cd tuntas
  rm -rf node_modules
EOF
}

##############################################################################
# Upgrade an existing installation to latest stable version(-u/--upgrade)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function upgrade() {
  cwctl_upgrade_check
  get_cw_version
  echo "Upgrading Tuntas to v$CW_VERSION (branch: $BRANCH)"

  # Warning for non-release branch upgrades
  if [ "$BRANCH" != "$TUNTAS_BRANCH" ]; then
    cat << EOF

⚠️  WARNING: Branch-specific upgrades are EXPERIMENTAL
⚠️  Switching between different versions/branches may cause:
   - Database migration conflicts
   - Asset compilation errors
   - Configuration incompatibilities
   - Data corruption or loss

⚠️  This is NOT recommended for production environments.
⚠️  Always backup your database before proceeding.

EOF
    read -p "Do you understand the risks and want to continue? [y/N]: " user_input
    user_input=${user_input:-N}
    if [[ ! "$user_input" =~ ^([yY][eE][sS]|[yY])$ ]]; then
      echo "Upgrade cancelled."
      exit 1
    fi
  fi

  sleep 3

   # Check if CW_VERSION is 4.0 or above
  if [[ "$(printf '%s\n' "$CW_VERSION" "4.0" | sort -V | head -n 1)" == "4.0" ]]; then
    echo "Tuntas v4.0 and above requires pgvector support in PostgreSQL."
    read -p "Does your postgres support pgvector and want to proceed with the upgrade? [y/N]: " user_input
    user_input=${user_input:-Y}
    if [[ "$user_input" =~ ^([yY][eE][sS]|[yY])$ ]]; then
      echo "Proceeding with the upgrade..."
    else
      echo "Upgrade aborted. Please install pgvector support before upgrading."
      echo "Read more at https://github.com/arifnurdiansyah92/tuntas/blob/tuntas/docs/deployment-guide.md"
      return 1
    fi
  fi

  upgrade_prereq
  upgrade_redis
  upgrade_node
  get_pnpm

  sudo -i -u tuntas << EOF

  # Navigate to the Tuntas directory
  cd tuntas

  # Pull the latest version of the specified branch
  git fetch
  git checkout "$BRANCH" && git pull

  # Ensure the ruby version is upto date
  # Parse the latest ruby version
  latest_ruby_version="\$(cat '.ruby-version')"
  rvm install "ruby-\$latest_ruby_version"
  rvm use "\$latest_ruby_version" --default

  # Update dependencies
  bundle
  pnpm i

  # Recompile the assets
  rake assets:precompile RAILS_ENV=production NODE_OPTIONS="--max-old-space-size=4096 --openssl-legacy-provider"

  # Migrate the database schema
  RAILS_ENV=production POSTGRES_STATEMENT_TIMEOUT=600s bundle exec rake db:migrate

EOF

  # Copy the updated services and targets based on existing deployment
  if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
    echo "Updating web-only deployment"
    cp /home/tuntas/tuntas/deployment/tuntas-web.1.service /etc/systemd/system/tuntas-web.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-web.target /etc/systemd/system/tuntas-web.target
  elif [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
    echo "Updating worker-only deployment"
    cp /home/tuntas/tuntas/deployment/tuntas-worker.1.service /etc/systemd/system/tuntas-worker.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-worker.target /etc/systemd/system/tuntas-worker.target
  else
    echo "Updating full deployment"
    cp /home/tuntas/tuntas/deployment/tuntas-web.1.service /etc/systemd/system/tuntas-web.1.service
    cp /home/tuntas/tuntas/deployment/tuntas-worker.1.service /etc/systemd/system/tuntas-worker.1.service
    cp /home/tuntas/tuntas/deployment/tuntas.target /etc/systemd/system/tuntas.target
  fi

  cp /home/tuntas/tuntas/deployment/tuntas /etc/sudoers.d/tuntas
  # TODO:(@vn) handle cwctl updates

  systemctl daemon-reload

  # Restart the appropriate tuntas target
  if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
    systemctl restart tuntas-web.target
  elif [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
    systemctl restart tuntas-worker.target
  else
    systemctl restart tuntas.target
  fi

}

##############################################################################
# Restart Tuntas server (-r/--restart)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function restart() {
  if [ -f "/etc/systemd/system/tuntas-web.target" ]; then
    systemctl restart tuntas-web.target
    systemctl status tuntas-web.target
  elif [ -f "/etc/systemd/system/tuntas-worker.target" ]; then
    systemctl restart tuntas-worker.target
    systemctl status tuntas-worker.target
  else
    systemctl restart tuntas.target
    systemctl status tuntas.target
  fi
}

##############################################################################
# Convert existing Tuntas deployment to different type (--convert)
# Globals:
#   DEPLOYMENT_TYPE
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function convert_deployment() {
  echo "Converting Tuntas deployment to: $DEPLOYMENT_TYPE"

  # Check if Tuntas is installed
  if [ ! -d "/home/tuntas/tuntas" ]; then
    echo "Tuntas installation not found. Use --install first."
    exit 1
  fi

  # Run the systemd service configuration which handles conversion logic
  configure_systemd_services

  echo "Deployment converted successfully to: $DEPLOYMENT_TYPE"
}

##############################################################################
# Install nginx and setup SSL (-w/--webserver)
# Globals:
#   domain_name
#   le_email
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function webserver() {
  if [ "$d" == "y" ]; then
     echo "Installing nginx"
  fi
  ssl
  #TODO(@vn): allow installing nginx only without SSL
}


##############################################################################
# Report cwctl events to hub
# Opt-in: does nothing unless ENABLE_HUB_TELEMETRY is "true" or "1".
# Globals:
#   TUNTAS_HUB_URL
#   ENABLE_HUB_TELEMETRY
# Arguments:
# event_name: Name of the event to report
# event_data: Data to report
# installation_identifier: Installation identifier
# Outputs:
#   None
##############################################################################
function report_event() {
  local event_name="$1"
  local event_data="$2"

  # Hub telemetry is opt-in: make no network call unless explicitly enabled
  case "${ENABLE_HUB_TELEMETRY:-false}" in
    [Tt][Rr][Uu][Ee]|1) ;;
    *) return 0 ;;
  esac

  TUNTAS_HUB_URL="https://hub.2.chatwoot.com/events"

  # get installation identifier
  local installation_identifier=$(get_installation_identifier)

  # Prepare the data for the request
  local data="{\"installation_identifier\":\"$installation_identifier\",\"event_name\":\"$event_name\",\"event_data\":{\"action\":\"$event_data\"}}"

  # Make the curl request to report the event
  curl -X POST -H "Content-Type: application/json" -d "$data" "$TUNTAS_HUB_URL" -s -o /dev/null
}


##############################################################################
# Get installation identifier
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   installation_identifier
##############################################################################
function get_installation_identifier() {

  local installation_identifier

  installation_identifier=$(sudo -i -u tuntas << "EOF"
  cd tuntas
  RAILS_ENV=production bundle exec rake instance_id:get_installation_identifier
EOF
)
  echo "$installation_identifier"
}

##############################################################################
# Print cwctl version (-v/--version)
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function version() {
  echo "cwctl v$CWCTL_VERSION"
}

##############################################################################
# Check if there is newer version of cwctl and upgrade if found
# Globals:
#   CWCTL_VERSION
#   TUNTAS_RAW_URL
#   TUNTAS_BRANCH
# Arguments:
# remote_version_url = URL to fetch the remote version from
# remote_version = Remote version of cwctl
# Outputs:
#   None
##############################################################################
function cwctl_upgrade_check() {
    echo "Checking for cwctl updates..."

    if [ -z "$TUNTAS_RAW_URL" ]; then
        echo "TUNTAS_RAW_URL is not set. Skipping cwctl update check."
        return 0
    fi

    local remote_version_url="$TUNTAS_RAW_URL/$TUNTAS_BRANCH/VERSION_CWCTL"
    local remote_version
    remote_version=$(curl -fsSL "$remote_version_url") || remote_version=""
    if [[ ! "$remote_version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
        echo "Could not fetch the latest cwctl version from $remote_version_url. Skipping cwctl update check."
        return 0
    fi

    #Check if pip is not installed, and install it if not
    if ! command -v pip3 &> /dev/null; then
        echo "Installing pip..."
        apt-get install -y python3-pip
    fi

    # Check if packaging library is installed, and install it if not
    if ! python3 -c "import packaging.version" &> /dev/null; then
        echo "Installing packaging library..."
        install_packaging
    fi

    needs_update=$(python3 -c "from packaging import version; v1 = version.parse('$CWCTL_VERSION'); v2 = version.parse('$remote_version'); print(1 if v2 > v1 else 0)")

    if [ "$needs_update" -eq 1 ]; then
        echo "Upgrading cwctl from $CWCTL_VERSION to $remote_version"
        upgrade_cwctl
        echo $'\U0002713 Done'
        echo $'\U0001F680 Please re-run your command'
        exit 0
    else
        echo "Your cwctl is up to date"
    fi

}

##############################################################################
# Check for PEP 668 restrictions and install packaging accordingly
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function install_packaging() {
  ubuntu_version=$(lsb_release -r | awk '{print $2}')
  if [[ "$ubuntu_version" == "24.04" ]]; then
    echo "Detected Ubuntu 24.04. Installing packaging library using apt."
    apt-get install -y python3-packaging
  else
    echo "Installing packaging library using pip."
    python3 -m pip install packaging
  fi
}



##############################################################################
# upgrade cwctl
# Globals:
#   TUNTAS_RAW_URL
#   TUNTAS_BRANCH
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function upgrade_cwctl() {
    wget "$TUNTAS_RAW_URL/$TUNTAS_BRANCH/deployment/setup_20.04.sh" -O /usr/local/bin/cwctl > /dev/null 2>&1 && chmod +x /usr/local/bin/cwctl
}

##############################################################################
# main function that handles the control flow
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   None
##############################################################################
function main() {
  setup_logging

  if [ "$c" == "y" ]; then
    report_event "cwctl" "console" > /dev/null 2>&1
    get_console
  fi

  if [ "$h" == "y" ]; then
    report_event "cwctl" "help"  > /dev/null 2>&1
    help
  fi

  if [ "$i" == "y" ] || [ "$I" == "y" ]; then
    install
    report_event "cwctl" "install"  > /dev/null 2>&1
  fi

  if [ "$l" == "y" ]; then
    report_event "cwctl" "logs"  > /dev/null 2>&1
    get_logs
  fi

  if [ "$r" == "y" ]; then
    report_event "cwctl" "restart"  > /dev/null 2>&1
    restart
  fi

  if [ "$s" == "y" ]; then
    report_event "cwctl" "ssl"  > /dev/null 2>&1
    ssl
  fi

  if [ "$u" == "y" ] || [ "$U" == "y" ]; then
    report_event "cwctl" "upgrade"  > /dev/null 2>&1
    upgrade
  fi

  if [ "$w" == "y" ]; then
    report_event "cwctl" "webserver"  > /dev/null 2>&1
    webserver
  fi

  if [ "$v" == "y" ]; then
    report_event "cwctl" "version"  > /dev/null 2>&1
    version
  fi

  if [ "$C" == "y" ]; then
    report_event "cwctl" "convert"  > /dev/null 2>&1
    convert_deployment
  fi

}

main "$@"
