# Where this project lives on the cluster; sourced by deploy.sh, pull_results.sh and pipeline.sh.
# Defaults: ssh host alias "bre" and the account you log in with. Override with
# REMOTE_HOST=<alias> or CLUSTER_USER=<name> in the environment.
REMOTE_HOST=${REMOTE_HOST:-bre}
CLUSTER_USER=${CLUSTER_USER:-$(ssh -o BatchMode=yes -o ConnectTimeout=15 "$REMOTE_HOST" 'echo $USER')}
[ -n "$CLUSTER_USER" ] || { echo "cannot reach $REMOTE_HOST to read the cluster user name" >&2; exit 1; }
CLUSTER_BASE=/scratch/nca-course/$CLUSTER_USER/nca    # work folder (BASE in common.sh)
CLUSTER_KEEP=/project/nca-course/$CLUSTER_USER/nca    # results folder (KEEP in common.sh)
