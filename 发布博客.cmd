@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo [1/3] 收集改动...
git add -A

echo [2/3] 提交...
git commit -m "post"

echo [3/3] 推送...
git push

echo.
echo 完成。若上面出现 "Everything up-to-date" 说明没有新内容可发。
echo 若有红字报错，按提示处理后再双击一次，内容不会丢。
echo.
pause
