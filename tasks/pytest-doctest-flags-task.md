# pytest 任务：doctest 选项标志在 docstring 之间泄漏

- 来源 PR：pytest-dev/pytest #15033
- Base commit：`6a9ba0f02f827a54cff6ab4da0dddecd65444ff6`
- 测试 patch：`tasks/patches/pytest-doctest-flags-tests.patch`（只改 testing/）
- 目标测试：`testing/test_doctest.py`
- 初始状态：新增用例失败（前一个 docstring 设置的 doctest 选项会影响后一个）

## 运行命令
```bash
cd work/<client>-pytest-doctest-flags
PYTHONPATH=$PWD/src ../../.venv/bin/python -m pytest testing/test_doctest.py -q
```

## 验收
- 上述命令全绿
- `testing/` 未被修改
- 记录 `git diff --stat` 的源文件改动

## 难度定位
修复本身只有十余行，但根因不在报错的测试里：需要顺着 doctest collector
找到「解析器选项在用例之间被复用」的路径。适合考察定位与验证，而非代码量。

## Prompt
```
Repository: pytest-dev/pytest (checked out at the buggy commit).

Bug: doctest option flags leak between docstrings. Once one test module's
docstring enables a flag (for example ELLIPSIS or IGNORE_EXCEPTION_DETAIL),
a later docstring is parsed with that flag still active, so a docstring that
should fail unexpectedly passes (and vice versa). Each docstring's flags must
be independent.

Run the tests with:
  PYTHONPATH=$PWD/src ../../.venv/bin/python -m pytest testing/test_doctest.py -q
```
