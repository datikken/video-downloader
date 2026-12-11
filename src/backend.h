#pragma once

#include <QHash>
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QStringList>
#include <QVariantList>

class QEventLoopLocker;

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList jobs READ jobs NOTIFY jobsChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusMessageChanged)
    Q_PROPERTY(QString downloadsDirectory READ downloadsDirectory CONSTANT)
    Q_PROPERTY(int activeCount READ activeCount NOTIFY activeCountChanged)
    Q_PROPERTY(bool ytDlpAvailable READ ytDlpAvailable CONSTANT)

public:
    explicit Backend(const QString &downloadsDirectory = {}, const QString &ytDlpExecutable = {},
                     int maxConcurrent = 3, QObject *parent = nullptr);
    ~Backend() override;

    QVariantList jobs() const;
    QString statusMessage() const { return m_statusMessage; }
    QString downloadsDirectory() const { return m_downloadsDirectory; }
    int activeCount() const { return m_activeIds.size(); }
    bool ytDlpAvailable() const { return !m_ytDlpExecutable.isEmpty(); }

    Q_INVOKABLE void startDownloads(const QString &input, bool randomNames, bool limitLength, bool separateFolders);
    Q_INVOKABLE void cancelDownload(const QString &id);
    Q_INVOKABLE void openDownloads();
    Q_INVOKABLE void reportStatus(const QString &message);
    Q_INVOKABLE void quit();

signals:
    void jobsChanged();
    void statusMessageChanged();
    void activeCountChanged();
    void quitRequested();

private:
    enum class Stage { Metadata, Download };
    struct Job {
        QString id;
        QString url;
        QString title;
        QString state = "queued";
        QString error;
        QString outputBuffer;
        QString tempDirectory;
        QString outputTemplate;
        int progress = 0;
        bool randomName = false;
        bool limitLength = false;
        bool separateFolder = false;
        bool cancelled = false;
        Stage stage = Stage::Metadata;
        QProcess *process = nullptr;
        QEventLoopLocker *eventLoopLocker = nullptr;
    };

    void setStatusMessage(const QString &message);
    void publishJobs();
    void pumpQueue();
    void startMetadata(const QString &id);
    void startDownload(const QString &id);
    void handleOutput(const QString &id);
    void handleFinished(const QString &id, int exitCode, QProcess::ExitStatus exitStatus);
    void finishJob(const QString &id, const QString &state, const QString &error = {});
    bool cleanupTemporaryFiles(const Job &job) const;
    static QString sanitizeFilename(QString name, int maxLength);
    static QStringList splitUrls(const QString &input);

    QString m_downloadsDirectory;
    QString m_ytDlpExecutable;
    QString m_statusMessage;
    int m_maxConcurrent = 3;
    int m_nextId = 1;
    QHash<QString, Job> m_jobs;
    QStringList m_jobOrder;
    QSet<QString> m_activeIds;
};
