#!/usr/bin/env python3

import json
import os
import re
import sys
import urllib.request
import urllib.error
from pathlib import Path


GITHUB_API = "https://api.github.com"
ANTHROPIC_API = "https://api.anthropic.com/v1/messages"

MAX_PATCH_CHARS_PER_FILE = 12000
MAX_DIFF_CHARS = 80000

# [SpendLearning] Sonnet 5.5는 사고(thinking)가 항상 켜져 있고 그 토큰도 max_tokens에 포함된다.
MAX_OUTPUT_TOKENS = 16000
# [SpendLearning] 사고 과정 때문에 응답이 길어질 수 있어 Anthropic 호출 타임아웃을 늘린다.
ANTHROPIC_TIMEOUT_SECONDS = 600
GITHUB_TIMEOUT_SECONDS = 60
# [SpendLearning] 안전 분류기 거절 시 서버가 다른 모델로 자동 재시도하도록 한다.
FALLBACK_BETA = "server-side-fallback-2026-07-01"

PROMPT_DIR = Path(__file__).resolve().parent.parent / "prompts"

REVIEW_ASPECTS = {
    "review:bug": ("bug", "정확성 및 안정성"),
    "review:performance": ("performance", "성능 및 최적화"),
    "review:architecture": ("architecture", "설계 및 코드 품질"),
}

# [SpendLearning] 학습용/번들 데이터 JSON은 리뷰 대상이 아니다.
EXCLUDED_FILES = {
    "Package.resolved",
    "project.pbxproj",
    ".DS_Store",
    "seed_data.json",
    "vocabulary.json",
}


def request_json(url, method="GET", headers=None, body=None, timeout=GITHUB_TIMEOUT_SECONDS):
    data = (
        json.dumps(body).encode("utf-8")
        if body is not None
        else None
    )

    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers=headers or {},
    )

    with urllib.request.urlopen(request, timeout=timeout) as response:
        raw = response.read()
        return json.loads(raw) if raw else {}


def gh_request(method, path, token, body=None):
    return request_json(
        f"{GITHUB_API}{path}",
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
        body=body,
    )


def fetch_pr_files(repo, pr_number, token):
    files = []
    page = 1

    while True:
        chunk = gh_request(
            "GET",
            f"/repos/{repo}/pulls/{pr_number}/files"
            f"?per_page=100&page={page}",
            token,
        )

        files.extend(chunk)

        if len(chunk) < 100:
            break

        page += 1

    return files


def fetch_head_sha(repo, pr_number, token):
    pr = gh_request(
        "GET",
        f"/repos/{repo}/pulls/{pr_number}",
        token,
    )

    return pr["head"]["sha"]


def annotate_patch(filename, patch, limit):
    lines = [f"### {filename}"]
    valid_locations = set()

    left_line = 0
    right_line = 0
    size = len(lines[0]) + 1
    truncated = False

    for line in patch.splitlines():
        match = re.match(
            r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@",
            line,
        )

        locations = []

        if match:
            left_line = int(match.group(1))
            right_line = int(match.group(2))
            annotated = line

        elif line.startswith("\\"):
            continue

        elif line.startswith("+"):
            annotated = f"[RIGHT:{right_line}] {line}"
            locations.append(("RIGHT", right_line))
            right_line += 1

        elif line.startswith("-"):
            annotated = f"[LEFT:{left_line}] {line}"
            locations.append(("LEFT", left_line))
            left_line += 1

        elif line.startswith(" "):
            annotated = (
                f"[RIGHT:{right_line}/LEFT:{left_line}] {line}"
            )
            locations.append(("RIGHT", right_line))
            locations.append(("LEFT", left_line))
            right_line += 1
            left_line += 1

        else:
            continue

        if size + len(annotated) + 1 > limit:
            truncated = True
            break

        lines.append(annotated)
        size += len(annotated) + 1
        valid_locations.update(locations)

    if truncated:
        lines.append("... (일부 diff 생략)")

    return "\n".join(lines), valid_locations, truncated


def build_diff_text(files):
    blocks = []
    valid_locations = set()
    omitted_files = []
    total_size = 0

    for file in files:
        filename = file["filename"]
        patch = file.get("patch")

        # [SpendLearning] 삭제된 파일은 리뷰할 코드가 없고 diff 한도만 차지하므로 건너뛴다.
        if file.get("status") == "removed":
            continue

        if Path(filename).name in EXCLUDED_FILES:
            omitted_files.append(filename)
            continue

        if not patch:
            omitted_files.append(filename)
            continue

        remaining = MAX_DIFF_CHARS - total_size

        if remaining < 500:
            omitted_files.append(filename)
            continue

        block, locations, truncated = annotate_patch(
            filename,
            patch,
            min(MAX_PATCH_CHARS_PER_FILE, remaining),
        )

        blocks.append(block)
        total_size += len(block) + 2

        valid_locations.update(
            (filename, side, line)
            for side, line in locations
        )

        if truncated:
            omitted_files.append(f"{filename} (일부)")

    return (
        "\n\n".join(blocks),
        valid_locations,
        omitted_files,
    )


def load_prompt(aspect):
    common = (PROMPT_DIR / "common.md").read_text(
        encoding="utf-8"
    )

    specific = (PROMPT_DIR / f"{aspect}.md").read_text(
        encoding="utf-8"
    )

    return f"{common}\n\n{specific}"


def call_claude(system_prompt, diff_text, api_key, model):
    response = request_json(
        ANTHROPIC_API,
        method="POST",
        headers={
            "x-api-key": api_key,
            "anthropic-version": "2023-06-01",
            "anthropic-beta": FALLBACK_BETA,
            "Content-Type": "application/json",
        },
        body={
            "model": model,
            "max_tokens": MAX_OUTPUT_TOKENS,
            "fallbacks": "default",
            "system": system_prompt,
            "messages": [
                {
                    "role": "user",
                    "content": (
                        "아래 PR diff를 지정된 관점에서 검토한다.\n\n"
                        + diff_text
                    ),
                }
            ],
        },
        timeout=ANTHROPIC_TIMEOUT_SECONDS,
    )

    stop_reason = response.get("stop_reason")

    # [SpendLearning] 대체 모델로도 거절된 경우 content가 비어 있으므로 파싱 전에 명확히 실패시킨다.
    if stop_reason == "refusal":
        details = response.get("stop_details") or {}
        raise RuntimeError(
            f"AI가 리뷰 요청을 거절했습니다. (category: {details.get('category')})"
        )

    if stop_reason == "max_tokens":
        raise RuntimeError("AI 응답이 출력 토큰 제한을 초과했습니다.")

    usage = response.get("usage", {})

    print(
        f"Model: {response.get('model')}, "
        f"Input tokens: {usage.get('input_tokens', 0)}, "
        f"Output tokens: {usage.get('output_tokens', 0)}"
    )

    return "".join(
        block["text"]
        for block in response.get("content", [])
        if block.get("type") == "text"
    )


def parse_model_json(raw_text):
    cleaned = raw_text.strip()
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)

    result = json.loads(cleaned)

    if not isinstance(result, dict):
        raise ValueError("리뷰 응답이 JSON 객체가 아닙니다.")

    if not isinstance(result.get("summary"), str):
        raise ValueError("summary가 올바르지 않습니다.")

    if not isinstance(result.get("comments"), list):
        raise ValueError("comments가 올바르지 않습니다.")

    return result


def validate_comments(comments, valid_locations):
    validated = []
    seen = set()

    for comment in comments:
        if not isinstance(comment, dict):
            continue

        filename = comment.get("file")
        line = comment.get("line")
        side = comment.get("side", "RIGHT")
        severity = comment.get("severity")
        body = comment.get("body")

        if not isinstance(filename, str):
            continue

        if type(line) is not int:
            continue

        if side not in ("RIGHT", "LEFT"):
            continue

        if severity not in ("high", "medium", "low"):
            continue

        if not isinstance(body, str) or not body.strip():
            continue

        location = (filename, side, line)

        if location not in valid_locations:
            print(f"유효하지 않은 코멘트 위치 제외: {location}")
            continue

        if location in seen:
            continue

        seen.add(location)

        validated.append({
            "path": filename,
            "line": line,
            "side": side,
            "body": f"**[{severity.upper()}]** {body.strip()}",
        })

    return validated


def post_review(
    repo,
    pr_number,
    token,
    head_sha,
    aspect_title,
    summary,
    comments,
    omitted_files,
):
    body = f"## AI 코드 리뷰 - {aspect_title}\n\n{summary}"

    if omitted_files:
        body += "\n\n### 리뷰 범위 제한\n"
        body += "다음 파일은 전체 또는 일부가 검토에서 제외되었습니다.\n"
        body += "\n".join(
            f"- `{filename}`"
            for filename in omitted_files
        )

    payload = {
        "commit_id": head_sha,
        "body": body,
        "event": "COMMENT",
    }

    if comments:
        payload["comments"] = comments

    path = f"/repos/{repo}/pulls/{pr_number}/reviews"

    try:
        gh_request("POST", path, token, payload)

    except urllib.error.HTTPError as error:
        if error.code != 422 or not comments:
            raise

        print("라인 코멘트 등록 실패. 일반 리뷰로 등록합니다.")

        fallback_body = body
        fallback_body += "\n\n### 상세 코멘트\n"

        for comment in comments:
            fallback_body += (
                f"\n- `{comment['path']}:{comment['line']}` "
                f"({comment['side']})\n"
                f"  {comment['body']}\n"
            )

        gh_request(
            "POST",
            path,
            token,
            {
                "commit_id": head_sha,
                "body": fallback_body,
                "event": "COMMENT",
            },
        )


def main():
    token = os.environ["GITHUB_TOKEN"]
    api_key = os.environ["ANTHROPIC_API_KEY"]
    model = os.environ["ANTHROPIC_MODEL"]
    repo = os.environ["REPO"]
    pr_number = os.environ["PR_NUMBER"]
    head_sha = os.environ["HEAD_SHA"]
    review_label = os.environ["REVIEW_LABEL"]

    if not api_key or not model:
        raise RuntimeError(
            "ANTHROPIC_API_KEY와 ANTHROPIC_MODEL을 설정해야 합니다."
        )

    if review_label not in REVIEW_ASPECTS:
        print("지원하지 않는 리뷰 레이블입니다.")
        return

    aspect, aspect_title = REVIEW_ASPECTS[review_label]

    if fetch_head_sha(repo, pr_number, token) != head_sha:
        print("PR의 커밋이 변경되어 리뷰를 건너뜁니다.")
        return

    files = fetch_pr_files(repo, pr_number, token)

    diff_text, valid_locations, omitted_files = build_diff_text(
        files
    )

    if not diff_text:
        print("리뷰할 수 있는 변경 사항이 없습니다.")
        return

    system_prompt = load_prompt(aspect)

    raw_response = call_claude(
        system_prompt,
        diff_text,
        api_key,
        model,
    )

    result = parse_model_json(raw_response)

    comments = validate_comments(
        result["comments"],
        valid_locations,
    )

    if fetch_head_sha(repo, pr_number, token) != head_sha:
        print("리뷰 도중 커밋이 변경되어 리뷰 등록을 건너뜁니다.")
        return

    post_review(
        repo,
        pr_number,
        token,
        head_sha,
        aspect_title,
        result["summary"],
        comments,
        omitted_files,
    )

    print(f"[{aspect}] 리뷰 등록 완료: {len(comments)}개")


if __name__ == "__main__":
    try:
        main()

    except Exception as error:
        print(
            f"AI 리뷰 실행 실패: {type(error).__name__}: {error}",
            file=sys.stderr,
        )
        sys.exit(1)
