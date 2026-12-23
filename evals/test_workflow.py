"""Exercise both native implementations in disposable novel workspaces."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SHELL = os.environ.get("SKILL_SHELL", "pwsh" if os.name == "nt" else "bash")
POWERSHELL = Path(SHELL).stem in ("pwsh", "powershell")


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.book = Path(temp.name) / "测试 书稿"
        shutil.copytree(ROOT / "evals/fixtures/draft-gate-ready", self.book)
        self.outline = self.book / "大纲"
        self.freeze = self.outline / "细纲冻结清单.md"
        self.batch = self.outline / "批次细纲/第001-005章_v2.md"

    def invoke(self, tool, *args):
        prefix = [SHELL, "-NoProfile", "-File"] if POWERSHELL else [SHELL]
        script = ROOT / "scripts" / (tool + (".ps1" if POWERSHELL else ".sh"))
        result = subprocess.run([*prefix, str(script), *args], cwd=ROOT, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, encoding="utf-8", errors="replace")
        return result.returncode, result.stdout

    def gate(self, expected, chapter=3, reason=None):
        opts = ("-Workspace", "-Chapter") if POWERSHELL else ("--workspace", "--chapter")
        code, output = self.invoke("draft-gate-check", opts[0], self.book.as_posix(), opts[1], str(chapter))
        self.assertEqual(code, expected, output)
        if reason:
            self.assertIn(reason, output)

    def init(self, mode):
        code, output = self.invoke("init-novel", "旧城", "--mode", mode, "--workspace", self.book.as_posix())
        self.assertEqual(code, 0, output)

    def replace(self, file, before, after):
        text = file.read_text(encoding="utf-8-sig")
        self.assertIn(before, text)
        file.write_text(text.replace(before, after), encoding="utf-8")

    def test_continuation_starts_at_cp1_and_resumes(self):
        self.book = self.book.parent / "接力 续写"
        self.init("continuation")
        session = self.book / "SESSION.md"
        state = session.read_text(encoding="utf-8-sig")
        self.assertIn("CP1", state)
        self.assertNotIn("3 套创意", state)
        prompt = (self.book / "设定/提示词.md").read_text(encoding="utf-8-sig")
        self.assertIn("原稿", prompt)
        self.assertNotIn("金手指", prompt)
        self.assertIn("旧城", (self.book / "大纲/大纲.md").read_text(encoding="utf-8-sig"))
        session.write_text("当前阶段 CP2", encoding="utf-8")
        self.init("continuation")
        self.assertEqual(session.read_text(encoding="utf-8"), "当前阶段 CP2")

    def test_new_book_keeps_existing_user_files(self):
        self.book = self.book.parent / "新书"
        self.init("new")
        self.assertFalse((self.book / "设定/不可改动清单.md").exists())
        for name in ["SESSION.md", "大纲/大纲.md", "设定/提示词.md"]:
            text = (self.book / name).read_text(encoding="utf-8-sig")
            self.assertIn("旧城", text)
            self.assertNotIn("__NOVEL_NAME__", text)
        (self.book / "大纲/大纲.md").write_text("用户大纲", encoding="utf-8")
        (self.book / ".novel-name").write_bytes("旧城\r\n".encode("utf-8-sig"))
        self.init("new")
        self.assertEqual((self.book / "大纲/大纲.md").read_text(encoding="utf-8"), "用户大纲")

    def test_unfilled_outline(self):
        shutil.copyfile(ROOT / "assets/workspace/大纲/大纲.md", self.outline / "大纲.md")
        self.gate(1, reason="Phase 6")

    def test_only_frozen_version(self):
        self.batch.rename(self.batch.with_name("第001-005章_v1.md"))
        self.gate(1, reason="Phase 8")

    def test_cross_reference_is_not_an_outline(self):
        self.batch.write_text("## 第002章 残灶\n- 伏笔留给第003章揭晓。", encoding="utf-8")
        self.gate(1, reason="Phase 8")

    def test_empty_chapter_heading(self):
        self.batch.write_text("## 第003章 试丹\n\n## 第004章 赌局\n- 目标是赢下赌局。", encoding="utf-8")
        self.gate(1, reason="Phase 8")

    def test_batch_column_and_padded_decimal_chapters(self):
        self.freeze.write_text("| 批次 | 章节范围 | 状态 | 当前版本 | 可否写正文 |\n"
                               "|---|---|---|---|---|\n| B002 | 第008-009章 | 已冻结 | V2 | 是 |\n",
                               encoding="utf-8")
        path = self.batch.with_name("第008-009章_v2.md")
        path.write_text("## 第008章 夜访\n- 跟踪药商。\n## 第009章 拒绝\n- 拒绝交易。", encoding="utf-8")
        self.gate(0, 8)
        self.gate(0, 9)

    def test_single_chapter_must_match_frozen_range(self):
        self.replace(self.freeze, "第001-005章", "第003章")
        self.gate(1, reason="Phase 8")
        self.batch.rename(self.batch.with_name("第003章_v2.md"))
        self.gate(0)

    def test_missing_version(self):
        self.replace(self.freeze, "| V2 |", "| |")
        self.gate(1, reason="Phase 9")

    def test_missing_permission(self):
        self.replace(self.freeze, "| 是 |", "| 待定 |")
        self.gate(1, reason="Phase 9")

    def test_conflicting_rows(self):
        with self.freeze.open("a", encoding="utf-8") as file:
            file.write("\n| 第001-005章 | 解冻返修 | V3 | 否 | 待审 |\n")
        self.gate(1, reason="Phase 9")

    def test_negative_verdict(self):
        self.replace(self.outline / "细纲.md", "☑ 通过 / ☐ 未通过", "不通过")
        self.gate(1, reason="Phase 9")

    def test_approval_in_note_does_not_replace_empty_verdict(self):
        self.replace(self.outline / "细纲.md", "☑ 通过 / ☐ 未通过 | 时间线与丹方等级已对齐", " | 通过")
        self.gate(1, reason="Phase 9")

    def test_unconfirmed_human_review(self):
        self.replace(self.outline / "细纲.md", "人工介入节点已完成 | ☑", "人工介入节点已完成 | ☐")
        self.gate(1, reason="Phase 9")

    def test_placeholder_followed_by_appendix(self):
        self.batch.write_text("## 第003章 试丹\n- 待填\n## 附录\n- 登场角色", encoding="utf-8")
        self.gate(1, reason="Phase 8")

    def test_chapter_argument(self):
        self.gate(0, "003")
        self.gate(2, "zero")
        self.gate(2, "000")

    def test_continuation_mode_survives_missing_files(self):
        (self.book / ".novel-mode").write_text("continuation", encoding="utf-8")
        self.gate(1, reason="CP3")

    def test_canon_must_contain_locked_facts(self):
        canon = self.book / "设定/不可改动清单.md"
        canon.parent.mkdir()
        template = (ROOT / "assets/workspace/设定/不可改动清单.md").read_text(encoding="utf-8-sig")
        canon.write_text(template + "\n## 变更记录\n| 日期 | 操作 |\n|---|---|\n| 今天 | 待核对 |", encoding="utf-8")
        self.gate(1, reason="CP3")
        self.replace(canon, "|----------|------|------|----------|----------|",
                     "|----------|------|------|----------|----------|\n| C01 | 物品归属 | 残方属于主角 | 已发生 | 无 |")
        session = self.book / "SESSION.md"
        session.write_text("Frozen_Canon_Confirmed: false", encoding="utf-8")
        self.gate(1, reason="CP3")
        session.write_text("Frozen_Canon_Confirmed: true", encoding="utf-8")
        self.gate(0)


if __name__ == "__main__":
    unittest.main()
