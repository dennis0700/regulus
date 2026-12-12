# 更新记录 / Changelog

## 0.1.8 - 2026-12-12

### 新增 / Added

- 照片预览右侧新增可折叠的信息栏（工具栏最右边的按钮，或 ⌥⌘I）：RGB 直方图，以及拍摄时间、相机、镜头、焦距、光圈、快门、ISO、曝光补偿、尺寸和文件大小
  A collapsible info panel to the right of the photo preview (the rightmost toolbar button, or ⌥⌘I): an RGB histogram plus date taken, camera, lens, focal length, aperture, shutter, ISO, exposure compensation, dimensions and file size
- 照片模式的搜索新增相机、焦距、ISO 三类条件：相机按机型，焦距按实际焦距（读不到的归为「None」），ISO 按档位
  Search in Photos mode adds camera, focal length and ISO: cameras by model, focal lengths by the actual value (photos without one under "None"), ISO by band

### 改进 / Changed

- 工具栏右侧的按钮去掉外框，在网格和预览里样式一致
  The toolbar buttons on the right no longer have a frame, and look the same in the grid and the previews
- 搜索索引加入了拍摄参数，升级后第一次打开照片库会重新读取一次所有照片
  The search index now includes shooting details, so the first launch after updating reads every photo once

## 0.1.7 - 2026-12-02

### 改进 / Changed

- 照片库新增搜索索引（照片库里的隐藏文件 `.regulus/search-index.json`）：再次打开或重新扫描照片库时，只读新增和改动过的照片，星级、旗标、鸟种和拍摄日期出来得更快；搜索和搜索面板里的计数也不再每次逐张计算
  A search index for the library (the hidden file `.regulus/search-index.json` in the library): reopening or rescanning the library only reads new and changed photos, so stars, flags, species and dates appear sooner, and search and the counts in the search popover no longer go through every photo each time
- 在 Finder 或其他软件里新增、删除、移动或改名照片，索引会跟着更新；索引可以随时删除，下次打开会重建
  Photos added, deleted, moved or renamed in Finder or other apps update the index; it can be deleted at any time and is rebuilt on the next launch

## 0.1.6 - 2026-12-02

### 新增 / Added

- 工具栏正中新增「照片 / 观鸟」切换（也可以用「显示 › 观鸟功能」，⌥⌘B）。照片模式只保留导入、浏览、旗标和手动评分，可以当作普通的照片导入和预览工具；观鸟模式和以前一样，有 AI 评分、识别鸟种和鸟种信息。切换只影响界面，照片里的星级和鸟种都不变
  A Photos / Birding switch in the middle of the toolbar (also View › Birding Features, ⌥⌘B). Photos mode keeps importing, browsing, flags and manual ratings, for use as a plain photo import and preview tool; Birding mode adds AI rating, species ID and species info as before. Switching only changes the interface; ratings and species in your photos stay as they are
- 照片模式下：网格和大图不显示鸟种行，搜索直接打开拍摄日期，设置里只有「通用」
  In Photos mode the grid and preview drop the species line, search opens straight on the date taken, and Settings shows only General
- 第一次切到观鸟模式、模型还没下载时，会提示去「设置 › 模型」下载
  Switching to Birding mode without the models prompts you to download them in Settings › Models

### 改进 / Changed

- 新安装默认是照片模式；已经设置过照片库的用户升级后默认是观鸟模式
  New installs start in Photos mode; existing users with a library start in Birding mode
- 从相机（USB / PTP）导入时，如果相机不支持在电脑上删除照片（如很多 Sony 机身），不再显示「导入后删除相机里的原文件」，免得导入后才提示删除失败。这类相机可以改用读卡器或相机的大容量存储模式
  When importing from a camera over USB / PTP that cannot delete files from a computer (such as many Sony bodies), the "Delete originals from the camera after importing" option is hidden instead of failing after the import. Use a card reader or the camera's mass-storage mode to delete after importing
