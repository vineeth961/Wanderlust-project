#!/bin/bash
# Waits for ArgoCD to apply the new image tags and for the pods to pass their health checks.
# If the new pods do not become healthy, reverts the CD commit so ArgoCD restores the previous version.
# usage: verify_and_rollback.sh <backend-tag> <frontend-tag> <cd-commit-sha, may be empty>
set -u

BACKEND_TAG="$1"
FRONTEND_TAG="$2"
CD_COMMIT="${3:-}"
NS="${NS:-wanderlust}"
SYNC_TIMEOUT="${SYNC_TIMEOUT:-360}"
ROLLOUT_TIMEOUT="${ROLLOUT_TIMEOUT:-240}"
POLL="${POLL:-10}"

wait_for_image() { # <deployment> <tag>
    local end=$((SECONDS + SYNC_TIMEOUT)) image
    while true; do
        image=$(kubectl -n "$NS" get deployment "$1" -o jsonpath='{.spec.template.spec.containers[0].image}')
        [[ "$image" == *":$2" ]] && return 0
        (( SECONDS >= end )) && return 1
        sleep "$POLL"
    done
}

wait_for_sync() { # <backend-tag> <frontend-tag>
    echo "Waiting for ArgoCD to apply backend:$1 and frontend:$2"
    wait_for_image backend-deployment "$1" && wait_for_image frontend-deployment "$2"
}

healthy() {
    local d
    for d in backend-deployment frontend-deployment; do
        kubectl -n "$NS" rollout status "deployment/$d" --timeout="${ROLLOUT_TIMEOUT}s" || return 1
    done
}

tag_in_file() { # <backend|frontend>
    sed -n "s/.*image:.*wanderlust-$1-beta:\([^[:space:]]*\).*/\1/p" "kubernetes/$1.yaml"
}

if ! wait_for_sync "$BACKEND_TAG" "$FRONTEND_TAG"; then
    echo "ERROR: ArgoCD did not apply the new tags in time. Check ArgoCD (is auto-sync on?). No rollback done."
    exit 1
fi

if healthy; then
    echo "HEALTH CHECK PASSED"
    exit 0
fi

echo "HEALTH CHECK FAILED"
kubectl -n "$NS" get pods || true

if [[ -z "$CD_COMMIT" ]]; then
    echo "This run made no manifest commit, so there is nothing to revert."
    exit 1
fi

git fetch origin main && git merge --ff-only origin/main || { echo "ROLLBACK FAILED: cannot update local main"; exit 1; }

if [[ -n "$(git log --format=%h "$CD_COMMIT"..HEAD -- kubernetes/)" ]]; then
    echo "ROLLBACK SKIPPED: kubernetes/ changed again after this release. Check it by hand."
    exit 1
fi

echo "Rolling back: reverting $CD_COMMIT"
git revert --no-edit "$CD_COMMIT" && git push origin HEAD:main || { echo "ROLLBACK FAILED: revert or push failed"; exit 1; }

if wait_for_sync "$(tag_in_file backend)" "$(tag_in_file frontend)" && healthy; then
    echo "ROLLBACK COMPLETE: previous version is running"
else
    echo "ROLLBACK PUSHED, but the previous version is not confirmed healthy. Check ArgoCD now."
fi
exit 1
