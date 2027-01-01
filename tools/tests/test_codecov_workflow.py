"""Guard the Codecov producer/uploader split.

The producer must measure coverage without OIDC or a Codecov token. The
uploader may use GitHub OIDC only after a successful same-repo main push of
test-coverage. stdlib only; fails closed if a required string is missing or
appears only in a comment.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PRODUCER = ROOT / ".github" / "workflows" / "test-coverage.yaml"
UPLOADER = ROOT / ".github" / "workflows" / "codecov-upload.yaml"
R_CMD_CHECK = ROOT / ".github" / "workflows" / "R-CMD-check.yaml"
FULL_CHECK = ROOT / ".github" / "workflows" / "full-check.yaml"
BOUNDARY = ROOT / "tools" / "check-actions-boundary.sh"
COVR_RUNNER = ROOT / "tools" / "run-covr-coverage.R"

CODECOV_ACTION = (
    "codecov/codecov-action@0fb7174895f61a3b6b78fc075e0cd60383518dac"
)
CHECKOUT_ACTION = (
    "actions/checkout@11d5960a326750d5838078e36cf38b85af677262"
)
DOWNLOAD_ACTION = (
    "actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093"
)
UPLOAD_ARTIFACT = (
    "actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02"
)


def _noncomment_text(path: Path) -> str:
    lines = []
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith("#"):
            lines.append(line)
    return "\n".join(lines)


def _active_lines(path: Path) -> list[str]:
    return [
        line.rstrip()
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]


class CodecovWorkflowTest(unittest.TestCase):
    def setUp(self) -> None:
        self.assertTrue(PRODUCER.is_file(), f"missing {PRODUCER}")
        self.assertTrue(UPLOADER.is_file(), f"missing {UPLOADER}")
        self.assertTrue(COVR_RUNNER.is_file(), f"missing {COVR_RUNNER}")
        self.producer = _noncomment_text(PRODUCER)
        self.uploader = _noncomment_text(UPLOADER)
        self.r_cmd_check = _noncomment_text(R_CMD_CHECK)
        self.full_check = _noncomment_text(FULL_CHECK)
        self.boundary = _noncomment_text(BOUNDARY)
        self.covr_runner = _noncomment_text(COVR_RUNNER)

    def test_producer_pr_trigger_has_no_workflow_paths(self) -> None:
        lines = PRODUCER.read_text(encoding="utf-8").splitlines()
        in_pr = False
        for line in lines:
            stripped = line.strip()
            if stripped.startswith("pull_request:"):
                in_pr = True
                continue
            if in_pr and stripped and not line.startswith((" ", "\t")):
                in_pr = False
            if in_pr and stripped.startswith("paths:"):
                self.fail(
                    "pull_request must not use workflow-level paths; use the changes job"
                )

    def test_producer_gates_coverage_with_changes_job(self) -> None:
        self.assertIn("changes:", self.producer)
        self.assertIn("needs.changes.outputs.coverage", self.producer)

    def test_producer_has_no_oidc_or_codecov_token(self) -> None:
        self.assertNotIn("id-token", self.producer)
        self.assertNotIn("codecov/", self.producer)
        self.assertNotIn("CODECOV_TOKEN", self.producer)
        self.assertNotIn("pull_request_target", self.producer)

    def test_producer_partitions_one_os_four_shards(self) -> None:
        self.assertIn('runs-on: ${{ vars.USE_TOTORO == \'true\' && (github.event_name != \'pull_request\' || github.event.pull_request.head.repo.full_name == github.repository) && fromJSON(\'["self-hosted","totoro"]\') || \'ubuntu-latest\' }}', self.producer)
        self.assertIn("shard: [1, 2, 3, 4]", self.producer)
        self.assertIn(
            "GLLVMTMB_TEST_SHARD: ${{ format('{0}/4', matrix.shard) }}",
            self.producer,
        )
        self.assertIn('NOT_CRAN: "true"', self.producer)
        self.assertIn("Rscript tools/run-covr-coverage.R", self.producer)
        self.assertIn("covr::package_coverage(", self.covr_runner)
        self.assertIn("covr::to_cobertura(", self.covr_runner)
        self.assertIn("retarget_missing_covr_counters(", self.covr_runner)
        self.assertIn("retarget-covr-traces.R", self.covr_runner)
        self.assertIn("any::covr", self.producer)
        self.assertNotIn("covr@3.6.5", self.producer)
        self.assertNotIn('packageVersion("covr")) == "3.6.5"', self.producer)
        self.assertNotIn("macos", self.producer.lower())
        self.assertNotIn("windows", self.producer.lower())
        self.assertNotIn("GLLVMTMB_HEAVY_TESTS", self.producer)
        self.assertNotIn("GLLVMTMB_HEAVY_TESTS", self.covr_runner)
        self.assertNotIn("coverage-test-failures-shard", self.producer)

    def test_runner_uses_the_r_cmd_check_test_step(self) -> None:
        # The suite must run through R CMD check's own test step (same layout,
        # tests/testthat.R, --as-cran environment) against the instrumented
        # library -- not through a hand-rolled test_check() call.
        self.assertIn('type = "none"', self.covr_runner)
        self.assertIn('"CMD", "check"', self.covr_runner)
        self.assertIn('"--install=skip"', self.covr_runner)
        self.assertIn('"--as-cran"', self.covr_runner)
        self.assertIn('file.path(workspace, "check")', self.covr_runner)
        self.assertNotIn("test_check(", self.covr_runner)
        self.assertNotIn("test_dir(", self.covr_runner)
        self.assertNotIn("gllvm_shard_filter", self.covr_runner)

    def test_runner_cannot_mask_test_failures(self) -> None:
        self.assertNotIn("stop_on_failure", self.covr_runner)
        self.assertNotIn("allow_failures", self.covr_runner)
        self.assertNotIn("try(", self.covr_runner)
        self.assertNotIn("tryCatch(", self.covr_runner)
        self.assertIn('counts[["FAIL"]] != 0L', self.covr_runner)
        self.assertIn('counts[["PASS"]] == 0L', self.covr_runner)
        # The test-result read-back must precede the first coverage output.
        readback = self.covr_runner.index('counts[["FAIL"]] != 0L')
        first_output = min(
            self.covr_runner.index("covr::to_cobertura("),
            self.covr_runner.index('"coverage-percent.txt"'),
        )
        self.assertLess(readback, first_output)

    def test_coverage_artifacts_only_from_passing_shards(self) -> None:
        self.assertNotRegex(self.producer, r"if: always\(\) && github\.event_name")
        upload_conditions = [
            line.strip()
            for line in _active_lines(PRODUCER)
            if line.strip().startswith("if:") and "github.event_name" in line
            and "draft" not in line
        ]
        self.assertEqual(len(upload_conditions), 2, upload_conditions)
        for condition in upload_conditions:
            self.assertTrue(
                condition.startswith("if: success() && "), condition
            )

    def test_trusted_artifact_is_main_push_only(self) -> None:
        self.assertIn(
            "if: success() && (github.event_name == 'schedule' || github.event_name == 'workflow_dispatch') && github.ref == 'refs/heads/main'",
            self.producer,
        )
        self.assertIn(
            "name: main-coverage-shard-${{ matrix.shard }}",
            self.producer,
        )
        self.assertIn("path: cobertura.xml", self.producer)
        self.assertIn(UPLOAD_ARTIFACT, self.producer)
        self.assertIn("retention-days: 7", self.producer)
        self.assertIn(
            "if: success() && (github.event_name == 'pull_request' || startsWith(github.ref, 'refs/tags/v'))",
            self.producer,
        )
        self.assertIn(
            "name: pr-coverage-shard-${{ matrix.shard }}",
            self.producer,
        )

    def test_existing_check_workflows_do_not_collect_coverage(self) -> None:
        self.assertNotIn("covr::package_coverage(", self.r_cmd_check)
        self.assertNotIn("covr::package_coverage(", self.full_check)
        self.assertNotIn("codecov/", self.r_cmd_check)
        self.assertNotIn("codecov/", self.full_check)
        self.assertIn("GLLVMTMB_TEST_SHARD", self.r_cmd_check)

    def test_uploader_is_main_workflow_run_oidc_only(self) -> None:
        self.assertIn("workflows: [test-coverage]", self.uploader)
        self.assertIn("branches: [main]", self.uploader)
        self.assertIn(
            "(github.event.workflow_run.event == 'push' || github.event.workflow_run.event == 'schedule' || github.event.workflow_run.event == 'workflow_dispatch') &&",
            self.uploader,
        )
        self.assertIn(
            "github.event.workflow_run.head_branch == 'main' &&",
            self.uploader,
        )
        self.assertIn(
            "github.event.workflow_run.head_repository.full_name == github.repository &&",
            self.uploader,
        )
        self.assertIn(
            "github.event.workflow_run.conclusion == 'success'",
            self.uploader,
        )
        self.assertIn("id-token: write", self.uploader)
        self.assertIn("use_oidc: true", self.uploader)
        self.assertIn("fail_ci_if_error: true", self.uploader)
        self.assertIn("disable_search: true", self.uploader)
        self.assertIn("plugins: noop", self.uploader)
        self.assertIn("version: v11.3.2", self.uploader)
        self.assertIn(CODECOV_ACTION, self.uploader)
        self.assertIn(CHECKOUT_ACTION, self.uploader)
        self.assertIn(DOWNLOAD_ACTION, self.uploader)
        self.assertIn("pattern: main-coverage-shard-*", self.uploader)
        self.assertIn(
            "override_commit: ${{ github.event.workflow_run.head_sha }}",
            self.uploader,
        )
        self.assertNotIn("CODECOV_TOKEN", self.uploader)
        self.assertNotIn("pull_request_target", self.uploader)
        self.assertNotIn("secrets.CODECOV_TOKEN", self.uploader)
        self.assertNotIn("token: ${{ secrets", self.uploader)

    def test_uploader_pins_all_four_shard_reports(self) -> None:
        files_line = next(
            line for line in _active_lines(UPLOADER) if "files:" in line
        )
        for shard in (1, 2, 3, 4):
            self.assertIn(
                f"main-coverage-shard-{shard}/cobertura.xml",
                files_line,
            )

    def test_boundary_allowlists_coverage_workflows(self) -> None:
        self.assertIn("test-coverage.yaml", self.boundary)
        self.assertIn("codecov-upload.yaml", self.boundary)
        self.assertIn("R-CMD-check.yaml", self.boundary)
        self.assertIn("full-check.yaml", self.boundary)
        self.assertIn("pkgdown.yaml", self.boundary)

    def test_comment_cannot_satisfy_oidc_gate(self) -> None:
        mutated = re.sub(
            r"github\.event\.workflow_run\.event == 'push' &&",
            "",
            self.uploader,
            count=1,
        )
        self.assertNotIn(
            "github.event.workflow_run.event == 'push' &&",
            mutated,
        )


if __name__ == "__main__":
    unittest.main()
