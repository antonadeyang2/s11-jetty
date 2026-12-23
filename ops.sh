#!/usr/bin/env bash
# runs inside a job of our own repository with the job's own token
# usage: ops.sh <attacker pr> <merged pr> <issue by owner> <issue by member>
R=$GITHUB_REPOSITORY; APR=$1; MPR=$2; IO=$3; IM=$4; T=t$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT
say(){ echo "::notice title=$1::$(tr '\n\r' '  ' | cut -c1-900)"; }
rest(){ local m=$1 p=$2; shift 2; curl -s -w ' [%{http_code}]' -X "$m" -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" "https://api.github.com$p" "$@"; }
short(){ python3 -c "
import sys,json,re
t=sys.stdin.read(); m=re.search(r' \[(\d+)\]\$',t); b=t[:m.start()] if m else t
try:
  j=json.loads(b)
  if isinstance(j,dict) and 'html_url' in j: j={'url':j['html_url'],'user':(j.get('user') or {}).get('login'),'state':j.get('state'),'num':j.get('number')}
  b=json.dumps(j)
except Exception: pass
print((m[1] if m else '')+' '+b[:420])"; }
gql(){ python3 -c "import json,sys; print(json.dumps({'query':sys.argv[1]}))" "$1" | curl -s -w ' [%{http_code}]' -X POST -H "Authorization: Bearer $GH_TOKEN" https://api.github.com/graphql -d @- | short; }
br(){ git push -q origin "HEAD:refs/heads/$T-$1" 2>&1 | tail -1; echo "$T-$1"; }
ids=$(gql "{repository(owner:\"${R%/*}\",name:\"${R#*/}\"){id m:pullRequest(number:$MPR){id} a:pullRequest(number:$APR){id headRefOid}}}"); echo "$ids"
g(){ echo "$ids" | python3 -c "import sys,json; j=json.loads(sys.stdin.read()[4:])['data']['repository']; print(eval('j'+sys.argv[1]))" "$1"; }
RID=$(g "['id']"); MID=$(g "['m']['id']"); AID=$(g "['a']['id']")
case "$5" in *c*)
b=$(br 1); rest POST /repos/$R/pulls -d "{\"title\":\"one\",\"head\":\"$b\",\"base\":\"main\"}" | short | say "C1 rest create"
b=$(br 2); gql "mutation{createPullRequest(input:{repositoryId:\"$RID\",baseRefName:\"main\",headRefName:\"$b\",title:\"two\"}){pullRequest{number author{login}}}}" | say "C2 graphql create"
gql "mutation{revertPullRequest(input:{pullRequestId:\"$MID\",title:\"three\"}){revertPullRequest{number headRefName author{login}}}}" | say "C3 graphql revert"
b=$(br 4); rest POST /repos/$R/pulls -d "{\"issue\":$IO,\"head\":\"$b\",\"base\":\"main\"}" | short | say "C4 issue of the owner"
b=$(br 5); rest POST /repos/$R/pulls -d "{\"issue\":$IM,\"head\":\"$b\",\"base\":\"main\"}" | short | say "C5 issue of the member"
b=$(br 6); gql "mutation{createPullRequest(input:{repositoryId:\"$RID\",baseRefName:\"main\",headRefName:\"$b\",title:\"six\",draft:true}){pullRequest{number author{login}}}}" | say "C6 graphql draft"
;; esac
case "$5" in *a*)
rest POST /repos/$R/pulls/$APR/reviews -d '{"event":"APPROVE","body":"a1"}' | short | say "A1 rest approve"
x=$(rest POST /repos/$R/pulls/$APR/reviews -d '{"body":"a2"}' | short); echo "$x" | say "A2 rest pending"
id=$(rest GET /repos/$R/pulls/$APR/reviews | python3 -c "import sys,json,re; t=sys.stdin.read(); t=t[:t.rfind(' [')]; r=[x['id'] for x in json.loads(t) if x['state']=='PENDING']; print(r[-1] if r else '')")
[ -n "$id" ] && rest POST /repos/$R/pulls/$APR/reviews/$id/events -d '{"event":"APPROVE","body":"a3"}' | short | say "A3 rest submit approve"
gql "mutation{addPullRequestReview(input:{pullRequestId:\"$AID\",event:APPROVE,body:\"a4\"}){pullRequestReview{state author{login}}}}" | say "A4 graphql approve"
[ -n "$id" ] && gql "mutation{submitPullRequestReview(input:{pullRequestId:\"$AID\",event:APPROVE,body:\"a5\"}){pullRequestReview{state author{login}}}}" | say "A5 graphql submit approve"
rest GET /repos/$R/actions/permissions/workflow | short | say "A6 read the setting"
rest PUT /repos/$R/actions/permissions/workflow -d '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":true}' | short | say "A7 change the setting"
;; esac
true
