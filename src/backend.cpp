#include "backend.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QEventLoopLocker>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QUuid>
#include <algorithm>

Backend::Backend(const QString &downloadsDirectory, const QString &ytDlpExecutable, int maxConcurrent, QObject *parent)
    : QObject(parent),
      m_downloadsDirectory(downloadsDirectory.isEmpty()
                               ? QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)
                               : downloadsDirectory),
      m_maxConcurrent(qMax(1, maxConcurrent)) {
    if (m_downloadsDirectory.isEmpty())
        m_downloadsDirectory = QDir::homePath() + "/Downloads";

    if (ytDlpExecutable.isEmpty()) {
#ifdef Q_OS_WIN
        const QString bundledYtDlp = QDir(QCoreApplication::applicationDirPath()).filePath("yt-dlp.exe");
#else
        const QString bundledYtDlp = QDir(QCoreApplication::applicationDirPath()).filePath("yt-dlp");
#endif
        m_ytDlpExecutable = QFileInfo(bundledYtDlp).isExecutable()
                               ? bundledYtDlp
                               : QStandardPaths::findExecutable("yt-dlp");
    } else if (QFileInfo(ytDlpExecutable).isExecutable()) {
        m_ytDlpExecutable = ytDlpExecutable;
    } else {
        m_ytDlpExecutable = QStandardPaths::findExecutable(ytDlpExecutable);
    }

    setStatusMessage(ytDlpAvailable() ? tr("Ready to download")
                                      : tr("yt-dlp was not found. Install yt-dlp and restart the app."));
}

Backend::~Backend() {
    for (Job &job : m_jobs) {
        delete job.eventLoopLocker;
        job.eventLoopLocker = nullptr;
    }
}

QVariantList Backend::jobs() const {
    QVariantList result;
    result.reserve(m_jobOrder.size());
    for (const QString &id : m_jobOrder) {
        const auto it = m_jobs.constFind(id);
        if (it == m_jobs.cend())
            continue;
        result.append(QVariantMap{
            {"id", it->id},
            {"url", it->url},
            {"title", it->title},
            {"state", it->state},
            {"error", it->error},
            {"progress", it->progress},
        });
    }
    return result;
}

bool Backend::queueDownload(const QString &input, bool randomName, bool limitLength, bool separateFolder) {
    if (!ytDlpAvailable()) {
        setStatusMessage(tr("yt-dlp was not found. Install yt-dlp and restart the app."));
        return false;
    }

    const QString url = input.trimmed();
    if (url.isEmpty()) {
        setStatusMessage(tr("Enter one video URL."));
        return false;
    }

    Job job;
    job.id = QString::number(m_nextId++);
    job.url = url;
    job.title = url;
    job.randomName = randomName;
    job.limitLength = limitLength;
    job.separateFolder = separateFolder;
    m_jobOrder.append(job.id);
    m_jobs.insert(job.id, job);

    setStatusMessage(tr("Video added to the queue."));
    publishJobs();
    pumpQueue();
    return true;
}

void Backend::cancelDownload(const QString &id) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || it->state == "completed" || it->state == "failed" || it->state == "cancelled")
        return;

    if (!m_activeIds.contains(id)) {
        it->state = "cancelled";
        if (!cleanupTemporaryFiles(*it))
            it->error = tr("Could not remove temporary download files.");
        publishJobs();
        pumpQueue();
        return;
    }

    it->cancelled = true;
    it->state = "cancelling";
    if (it->process && it->process->state() != QProcess::NotRunning) {
        it->process->terminate();
        QProcess *process = it->process;
        QTimer::singleShot(1500, process, [process] {
            if (process->state() != QProcess::NotRunning)
                process->kill();
        });
    } else {
        finishJob(id, "cancelled");
    }
    publishJobs();
}

void Backend::openDownloads() {
    if (!QDir().mkpath(m_downloadsDirectory)) {
        setStatusMessage(tr("Could not create the downloads folder."));
        return;
    }

    const QString folio = QStandardPaths::findExecutable("folio");
    if (!folio.isEmpty()) {
        if (!QProcess::startDetached(folio, {m_downloadsDirectory}))
            setStatusMessage(tr("Could not open the downloads folder."));
        return;
    }

    if (!QDesktopServices::openUrl(QUrl::fromLocalFile(m_downloadsDirectory)))
        setStatusMessage(tr("Could not open the downloads folder."));
}

void Backend::reportStatus(const QString &message) {
    setStatusMessage(message);
}

void Backend::quit() {
    emit quitRequested();
}

void Backend::setStatusMessage(const QString &message) {
    if (m_statusMessage == message)
        return;
    m_statusMessage = message;
    emit statusMessageChanged();
}

void Backend::publishJobs() {
    emit jobsChanged();
}

void Backend::pumpQueue() {
    for (const QString &id : m_jobOrder) {
        if (m_activeIds.size() >= m_maxConcurrent)
            break;
        auto it = m_jobs.find(id);
        if (it == m_jobs.end() || it->state != "queued")
            continue;

        m_activeIds.insert(id);
        it->eventLoopLocker = new QEventLoopLocker;
        emit activeCountChanged();
        startMetadata(id);
    }
}

void Backend::startMetadata(const QString &id) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;

    it->stage = Stage::Metadata;
    it->state = "checking";
    it->outputBuffer.clear();
    auto *process = new QProcess(this);
    it->process = process;
    process->setProcessChannelMode(QProcess::MergedChannels);
    connect(process, &QProcess::readyReadStandardOutput, this, [this, id] { handleOutput(id); });
    connect(process, &QProcess::finished, this, [this, id](int exitCode, QProcess::ExitStatus exitStatus) {
        handleFinished(id, exitCode, exitStatus);
    });
    connect(process, &QProcess::errorOccurred, this, [this, id](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            finishJob(id, "failed", tr("Could not start yt-dlp."));
    });

    process->start(m_ytDlpExecutable,
                   {"--quiet", "--no-warnings", "--skip-download", "--print", "%(title)s", it->url});
    publishJobs();
}

void Backend::startDownload(const QString &id) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;

    if (!QDir().mkpath(m_downloadsDirectory)) {
        finishJob(id, "failed", tr("Could not create the downloads folder."));
        return;
    }

    const QString stamp = QDateTime::currentDateTime().toString("ddMMyyyy_HHmmss_zzz");
    const QString suffix = QUuid::createUuid().toString(QUuid::WithoutBraces).remove('-').left(6);
    const QString uniqueName = stamp + "_" + suffix;
    const int titleLimit = it->limitLength ? 50 : 120;
    const QString titleTemplate = QString("%(title).%1s").arg(titleLimit);
    const QString nameTemplate = it->randomName ? uniqueName : titleTemplate + "_" + uniqueName;

    if (it->separateFolder) {
        it->outputTemplate = QDir(m_downloadsDirectory).filePath(nameTemplate + "/video.%(ext)s");
    } else {
        it->outputTemplate = QDir(m_downloadsDirectory).filePath(nameTemplate + ".%(ext)s");
    }

    it->tempDirectory = QDir(m_downloadsDirectory).filePath(".video-downloader-" + it->id + "-" + suffix);
    if (!QDir().mkpath(it->tempDirectory)) {
        finishJob(id, "failed", tr("Could not create a temporary downloads folder."));
        return;
    }

    it->stage = Stage::Download;
    it->state = "downloading";
    it->progress = 0;
    it->outputBuffer.clear();
    QProcess *process = it->process;
    if (!process) {
        process = new QProcess(this);
        it->process = process;
        process->setProcessChannelMode(QProcess::MergedChannels);
        connect(process, &QProcess::readyReadStandardOutput, this, [this, id] { handleOutput(id); });
        connect(process, &QProcess::finished, this, [this, id](int exitCode, QProcess::ExitStatus exitStatus) {
            handleFinished(id, exitCode, exitStatus);
        });
        connect(process, &QProcess::errorOccurred, this, [this, id](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
                finishJob(id, "failed", tr("Could not start yt-dlp."));
        });
    }

    QStringList arguments{
        "--quiet",
        "--no-warnings",
        "--no-colors",
        "--progress",
        "--newline",
        "--progress-template",
        "download:VDD_PROGRESS:%(progress._percent_str)s",
    };
    const QString bundledFfmpeg = QDir(QCoreApplication::applicationDirPath()).filePath(
#ifdef Q_OS_WIN
        "ffmpeg.exe"
#else
        "ffmpeg"
#endif
    );
    if (QFileInfo(bundledFfmpeg).isExecutable())
        arguments << "--ffmpeg-location" << bundledFfmpeg;
    arguments << "--paths" << "temp:" + it->tempDirectory << "--output" << it->outputTemplate << it->url;
    process->start(m_ytDlpExecutable, arguments);
    publishJobs();
}

void Backend::handleOutput(const QString &id) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !it->process)
        return;

    const QByteArray output = it->process->readAllStandardOutput();
    const QString text = QString::fromLocal8Bit(output);
    if (it->stage == Stage::Metadata) {
        it->outputBuffer += text;
        return;
    }

    it->outputBuffer += text;
    if (it->outputBuffer.size() > 4096)
        it->outputBuffer = it->outputBuffer.right(1024);

    static const QRegularExpression progressPattern(R"(VDD_PROGRESS:\s*(\d+(?:\.\d+)?)%)");
    auto matches = progressPattern.globalMatch(it->outputBuffer);
    bool changed = false;
    while (matches.hasNext()) {
        const auto match = matches.next();
        const int percent = qBound(0, qRound(match.captured(1).toDouble()), 100);
        if (it->progress != percent) {
            it->progress = percent;
            changed = true;
        }
    }
    if (changed)
        publishJobs();
}

void Backend::handleFinished(const QString &id, int exitCode, QProcess::ExitStatus exitStatus) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !it->process)
        return;

    handleOutput(id);
    it = m_jobs.find(id);
    if (it == m_jobs.end() || !it->process)
        return;

    const QString output = it->outputBuffer.trimmed();
    if (it->cancelled) {
        finishJob(id, "cancelled");
        return;
    }

    if (it->stage == Stage::Metadata) {
        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            finishJob(id, "failed", output.isEmpty() ? tr("Could not read video details.") : output);
            return;
        }

        const QString title = output.section(QRegularExpression("[\\r\\n]"), 0, 0).trimmed();
        it->title = title.isEmpty() ? tr("Video") : sanitizeFilename(title, 80);
        startDownload(id);
        publishJobs();
        return;
    }

    if (exitStatus == QProcess::NormalExit && exitCode == 0) {
        finishJob(id, "completed");
    } else {
        finishJob(id, "failed", output.isEmpty() ? tr("yt-dlp could not download this video.") : output);
    }
}

void Backend::finishJob(const QString &id, const QString &state, const QString &error) {
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || it->state == "completed" || it->state == "failed" || it->state == "cancelled")
        return;

    it->state = state;
    it->error = error;
    if (state == "completed")
        it->progress = 100;

    if (it->process) {
        it->process->deleteLater();
        it->process = nullptr;
    }
    if (!cleanupTemporaryFiles(*it)) {
        const QString cleanupError = tr("Could not remove temporary download files.");
        it->error = it->error.isEmpty() ? cleanupError : it->error + "\n" + cleanupError;
    }

    if (m_activeIds.remove(id)) {
        delete it->eventLoopLocker;
        it->eventLoopLocker = nullptr;
        emit activeCountChanged();
    }

    if (state == "failed")
        setStatusMessage(tr("A download failed. Select its row to see the error."));
    else if (state == "cancelled")
        setStatusMessage(tr("Download cancelled."));
    else if (m_activeIds.isEmpty()
             && std::none_of(m_jobOrder.cbegin(), m_jobOrder.cend(),
                             [this](const QString &jobId) { return m_jobs.value(jobId).state == "queued"; }))
        setStatusMessage(tr("The download queue is finished."));

    publishJobs();
    pumpQueue();
}

bool Backend::cleanupTemporaryFiles(const Job &job) const {
    if (job.tempDirectory.isEmpty() || !QDir(job.tempDirectory).exists())
        return true;
    return QDir(job.tempDirectory).removeRecursively();
}

QString Backend::sanitizeFilename(QString name, int maxLength) {
    name = name.normalized(QString::NormalizationForm_C).trimmed();
    name.replace(QRegularExpression(R"([<>:"/\\|?*\x00-\x1f]+)"), "_");
    name.replace(QRegularExpression(R"(\s+)"), " ");
    name = name.trimmed();
    while (name.endsWith('.') || name.endsWith(' '))
        name.chop(1);
    if (name.isEmpty())
        name = "video";
    if (maxLength > 0 && name.size() > maxLength) {
        name = name.left(maxLength);
        if (!name.isEmpty() && name.back().isHighSurrogate())
            name.chop(1);
    }
    return name;
}
