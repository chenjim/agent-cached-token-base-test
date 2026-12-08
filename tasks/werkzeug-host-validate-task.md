# werkzeug 任务：校验 Host 头里的非法字符

- 来源 PR：pallets/werkzeug #3113
- Base commit：`ef10b724f500f9c3f28f117a4f2a62ca273ff6fb`
- 测试 patch：`tasks/patches/werkzeug-host-validate-tests.patch`（只改 tests/）
- 目标测试：`tests/sansio/test_utils.py`
- 初始状态：新增用例失败（非法 host 未抛 `SecurityError`）

## 运行命令
```bash
cd work/<client>-werkzeug-host-validate
PYTHONPATH=$PWD/src ../../.venv/bin/python -m pytest tests/sansio/test_utils.py -q
```

## 验收
- 上述命令全绿
- `tests/` 未被修改
- 记录 `git diff --stat` 的源文件改动

## 难度定位
改动跨 `sansio/utils.py` 与 `wsgi.py` 两个模块，既要拒绝非法字符，又不能
破坏已有的 unix socket / 缺省 host 推断路径，属于「改一处、别处回归」型。

## Prompt
```
Repository: pallets/werkzeug (checked out at the buggy commit).

Bug: get_host accepts host values it should reject. Values such as an empty
string, "a.test:8080@b.test", a non-numeric port like "a.test:port", a
malformed IPv6 literal "[z:443]:8080", and the unix-socket sentinel
"unix/socket" are all accepted or silently coerced instead of raising
SecurityError. The same validation must hold on the WSGI side, without
breaking the existing host/port inference paths.

Run the tests with:
  PYTHONPATH=$PWD/src ../../.venv/bin/python -m pytest tests/sansio/test_utils.py -q
```
