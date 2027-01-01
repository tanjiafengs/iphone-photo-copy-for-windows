![iPhone Photo Copy for Windows: copy only your new iPhone photos and videos to a Windows laptop](docs/cover.png)

# iPhone Photo Copy for Windows

A small, free Windows app that copies photos and videos from your iPhone to your PC with a cable. You name a folder, tick the months you want and press Copy. Next time, it skips what you already copied.

- **Nothing to install.** It uses what Windows already has. No iCloud, no account, no internet.
- **Only copies new files.** It remembers what you copied before.
- **Shows real month names.** "November 2026" instead of `202611__`.
- **Safe to interrupt.** If the cable comes out, press Copy again and it continues.
- **Checks every file.** File sizes are compared with the iPhone.
- **Never deletes or changes anything on your iPhone.**

## Download

1. On this page, click the green **Code** button, then **Download ZIP**.
2. Right-click the ZIP and choose **Extract All**. The app does not work from inside the ZIP.
3. Open the extracted folder and double-click **Start iPhone Photo Copy**.

Windows may show a warning because the app is not signed. If you are happy to run it, choose **More info**, then **Run anyway**. All the code is in this repository, so you can read it first.

**You need:** Windows 10 or 11, and a USB cable that carries data (some only charge).

## Set up your iPhone (once)

1. Open **Settings > Apps > Photos**. On older iOS versions it is **Settings > Photos**.
2. Under **Transfer to Mac or PC**, choose **Keep Originals**. The Automatic option converts files while copying, which can cause errors.
3. If you use iCloud Photos, check whether **Optimize iPhone Storage** is on. If it is, some originals are only in iCloud, and no cable copy can get them. Choose **Download and Keep Originals** and let it finish first.

## How to use

### 1. Name your folder and choose the months

Plug in the iPhone, unlock it and tap **Trust** or **Allow**. Type a folder name, then tick the iPhone folders you want.

<img src="docs/1-choose.png" width="520" alt="App window with the folder name 2026 Oct-Dec typed in and four months ticked">

| Option | What it does |
| --- | --- |
| **All files directly in this folder** | Puts every photo and video straight into your new folder |
| **Keep iPhone folders inside** | Keeps a subfolder for each iPhone folder |
| **Skip photos and videos I copied before** | Copies only what is new since last time |

After your first copy, the app ticks the months since your last copy for you.

### 2. Press Copy

Keep the iPhone unlocked and plugged in until it finishes.

<img src="docs/2-copying.png" width="520" alt="App window while copying, with a progress bar and the time left">

### 3. Check your photos

Press **Open folder** and look through the files before you delete anything from your iPhone.

<img src="docs/3-done.png" width="520" alt="App window after copying, showing how many files were copied and skipped">

*The pictures are illustrations with sample data. The window on your PC may look slightly different.*

## Problems and fixes

| Problem | Try this |
| --- | --- |
| **No iPhone found** | Unlock the iPhone, tap Trust, then press Refresh. Try another cable or USB port. If it still fails, install **Apple Devices** from the Microsoft Store. |
| **iPhone found, but not sharing photos** | Unlock it, tap Allow or Trust, then press Refresh. |
| **Copying stopped halfway** | Reconnect, then press Copy again with the same folder name. |
| **Some photos are missing** | They may be only in iCloud. See step 3 of the iPhone setup. |
| **There is a file called `_Please check.txt`** | It lists files that failed or have a different size. Set the iPhone to Keep Originals, then copy again. |
| **A file is named `IMG_0001 (2)`** | Two months had the same file name. Both were kept. |
| **It skips photos I deleted from my PC** | Untick **Skip photos and videos I copied before**. |
| **`.HEIC` photos do not open** | Install **HEIF Image Extensions** from the Microsoft Store. |

## Privacy

The app does not use the internet. It keeps a list of copied file names, sizes and dates, plus your last folder location, in `%LOCALAPPDATA%\iPhonePhotoCopy`. Delete that folder to make it forget everything.

To remove the app, delete its folder.

## For developers

Plain Windows PowerShell 5.1 and WPF, with no dependencies and no build step.

- `app.ps1`: the window
- `core.ps1`: finds the iPhone and copies the files, using the Windows Shell
- `Start iPhone Photo Copy.cmd`: starts the app

Found a bug? Open an issue with your Windows version, iPhone model and iOS version, and a screenshot. Hide anything private first.

## License

[MIT](LICENSE). Free to use, change and share, with no warranty. Always keep a second backup of photos you care about.

This project is not affiliated with or endorsed by Apple or Microsoft. iPhone is a trademark of Apple Inc. Windows is a trademark of the Microsoft group of companies.
