#!/bin/sh
# chkconfig: 345 98 20
# description: Startup script for Ekispert Web Service
# processname: eeed 
# config: /usr/local/exp-web-service/eeed/etc/eeed.conf
# pidfile: /var/run/eeed.pid

# EEE Version Name
EEE_BASE=/usr/local/ekispert
CONF_DIR=/etc
PID_BASE=/var/run

start(){
  PID=$PID_BASE/eeed.pid 
  if [ -f $EEE_BASE/start-eeed.sh ]; then
    echo -n "Starting EEE: "
    if [ -f $PID ]; then
      echo "[Error]"
      exit 1
    else
      sh $EEE_BASE/start-eeed.sh ${EEE_BASE} ${CONF_DIR}
      touch $PID 
      pgrep -n eeed > $PID 
      echo "[OK]"
    fi
  fi
}  

stop(){
  PID=$PID_BASE/eeed.pid 
  if [ -f $EEE_BASE/stop-eeed.sh ]; then
    echo -n "Shutting down EEE: "
    if [ -f $PID ]; then
      sh $EEE_BASE/stop-eeed.sh `cat $PID`
      rm -f $PID 
      echo "[OK]"
    else
      echo "[Error]"
      exit 1
    fi
  fi
}

status(){
  PID=$PID_BASE/eeed.pid 
  if [ -e $PID ]; then
    echo "Running EEE list: "
    echo "`cat $PID`"
  else
    echo "Not Running EEE"
    exit 3
  fi
}

case "$1" in
  start)
    start
    ;;
  stop)
    stop
    ;;
  status)
    status
    ;;
  *)
    echo "Usage: $0 {start|stop|status}"
    exit 1
esac
exit 0
