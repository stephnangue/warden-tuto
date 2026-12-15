# Ship a GitLab issue

## What it does

You take an issue of a GitLab project and ship it the way a careful teammate would:

- one **integration branch** for the issue;
- one **merge request per part** into that branch, which you merge yourself once its pipeline
  passes;
- a last merge request from the integration branch into `main`, which **a person** reviews and
  merges. You never merge into `main`.

Read the `gitlab` skill too: it says how to call GitLab's API through Warden. Use your role's `url`
for every call.

## Git

Git goes through Warden too. A clone's address names your role as the user name, and your JWT is
the password, which your git hands Warden when it asks:

```bash
git clone "${WARDEN_ADDR%%://*}://<role>@${WARDEN_ADDR#*://}/v1/gitlab/gateway/<group>/<project>.git"
```

Run every git command inside the clone. Fetch and push reuse its remote.

## The steps

Name the project by its path with `/` written `%2F`, such as `team%2Fnotes`. Send JSON bodies with
`Content-Type: application/json`.

1. **Read the issue**: `GET …/projects/<project>/issues/<iid>`. Its description lists the parts. If
   it doesn't, split the work yourself into parts that each pass the tests on their own.
2. **Create the integration branch** `feature/<iid>-<slug>` from `main`, and push it. `<slug>` is
   two or three words of the issue's title, such as `tag-notes`.
3. **For each part, in order:**
   1. Fetch, then branch from the integration branch as it is on GitLab:
      `git switch -c feature/<iid>-<slug>-<n> origin/feature/<iid>-<slug>`.
   2. Make the change, with its tests. Run the tests as the pipeline does (`.gitlab-ci.yml`).
   3. Commit, and push.
   4. Open a merge request into the integration branch: `POST …/merge_requests` with
      `source_branch`, `target_branch`, `title`, and a `description` that names the issue, such as
      `Part 1 of #1: storage.` Warden refuses a merge request whose description names no issue.
   5. Wait for its pipeline: `GET …/merge_requests/<mr-iid>` every 5 seconds, until
      `head_pipeline.status` is `success` or `failed`.
   6. If it failed, read the log of the failed job (`GET …/pipelines/<id>/jobs`, then
      `GET …/jobs/<job-id>/trace`), fix the change, push, and wait again.
   7. Once it passed, merge it: `PUT …/merge_requests/<mr-iid>/merge`.
4. **Open the last merge request**, from the integration branch into `main`. Its description lists
   the parts, and ends with `Closes #<iid>.` so that the issue closes when a person merges it.
   **Don't merge it.**
5. **Report**: the merge requests you opened and merged, and the address (`web_url`) of the last
   one, which waits for a person.

## Answers to expect

| Answer | From | Means |
|---|---|---|
| `{"message":"401 Unauthorized"}` on a merge into `main` | GitLab | You may not merge into `main`: a person does. Your JWT is fine. |
| `{"message":"405 Method Not Allowed"}` on a merge | GitLab | The pipeline hasn't passed, or is still running. Wait for it. |
| `pre-receive hook declined` on a push to `main` | GitLab | `main` is protected. Push a branch instead. |
| `403` with `insufficient_granular_scope` | GitLab | The token Warden made for you doesn't reach this project, or can't do this. |
| `403` with `{"errors":["permission denied"]}` | Warden | Your role's policy refuses this request. |
| `401` with `{"errors":[…]}` | Warden | Your JWT expired. Ask the person who runs you for a new one. |

Don't work around a refusal: no other branch name to reach `main`, no other project, no other role.
Say what was refused, and by whom, and go on with what you may do.
