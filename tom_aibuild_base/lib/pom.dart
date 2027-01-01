/// The POM — the Tom AI Object Model of a Tom root's `_ai` folder — in
/// Dart: its todo part, read tolerantly in every todo file kind and written
/// through `tom_todo_model`'s codec (atomic write, re-read check, the
/// `blocking` sync across quests, process positions inside the todo); its
/// records, process definitions, roles and aspects (document edit), the
/// quest configuration (the lock protocol), the Q&A journal and host trail
/// (append only), the Q&A trail (one atomic file per entry), memory and
/// reviews ([PomRecords]); its running state — queue, inbox, sessions,
/// chat variables, panel state — under the lock with the revision stamp, and
/// the Needs-attention store ([PomRuntime]).
library;

export 'src/pom/attention.dart'
    show
        AttentionActions,
        AttentionEntry,
        AttentionException,
        AttentionMode,
        AttentionStore,
        AttentionWaitOutcome,
        AttentionWaitResult,
        attentionFolderFrom,
        attentionFormatVersion,
        attentionIdPattern,
        attentionMaxAge,
        attentionTempName,
        attentionTime,
        checkAttentionItem;
export 'src/pom/blocking.dart'
    show
        PomBlockingCache,
        PomBlockingChange,
        PomTodoAddress,
        PomTodoRelation,
        pomAffectedByWrite,
        pomBlockingRefFor,
        pomExpectedBlocking,
        pomLiveQuestTodoFiles,
        pomRecordAddress,
        pomRelationsOfText,
        pomResolveTodoRef,
        pomSameRefs,
        pomSyncBlockingAfterWrite,
        pomTodoScopeOf;
export 'src/pom/corpus_walk.dart'
    show
        corpusFixtureFolders,
        corpusRelativePath,
        corpusSkippedFolders,
        corpusSuffix,
        findCorpusFiles,
        isCorpusFileEntry,
        isLinkedWorktree,
        skippedCorpusFolder;
export 'src/pom/guard_corpus.dart'
    show AiCorpus, corpusOnDisk, forgetCorpusOnDisk;
export 'src/pom/file_lock.dart'
    show
        FileLockHeldException,
        acquireFileLock,
        fileLockStale,
        lockFileOf,
        readFileLock,
        realTargetOf,
        withFileLock;
export 'src/pom/journals.dart'
    show
        PomReadException,
        appendHostTrailEntry,
        appendQaJournalEntries,
        formatHostTrailEntry,
        formatQaJournalEntry,
        hostTrailFileName,
        journalLines,
        parseHostTrail,
        parseMemoryCandidates,
        parseMemoryCurated,
        parseQaJournal,
        parseQaTrail,
        parseReviewRecord,
        qaJournalFileName,
        qaJournalHeader,
        qaTrailDescription,
        qaTrailExtension,
        qaTrailFolder,
        qaTrailSchemaLine,
        qaTrailTimestamp,
        readQaTrail,
        readQaTrailFile,
        renderQaTrail,
        updateQaTrail,
        writeQaTrail;
export 'src/pom/locked_write.dart'
    show
        RunningStateChange,
        RunningStateFormat,
        keepRunningState,
        lockedRewrite,
        renderRunningState;
export 'src/pom/markdown_headers.dart'
    show
        documentHeaderLineOf,
        editDocumentHeader,
        editShortDescription,
        parseDocumentHeader,
        parseShortDescription,
        shortDescriptionLineOf;
export 'src/pom/memory_and_reviews.dart'
    show
        JournalWriteResult,
        PomMemory,
        candidatesFileName,
        defaultMemoryFile,
        formatCandidateText,
        memoryHost,
        renderReviewRecord,
        reviewChecks,
        withMemoryCandidates,
        withMemoryFacts,
        withMemorySection;
export 'src/pom/pom.dart'
    show
        Pom,
        PomFileChange,
        PomTodoCorpus,
        PomTodoHit,
        PomWriteResult,
        pomQualifiedTodoAddress;
export 'src/pom/pom_records.dart'
    show
        PomCodecs,
        PomRecords,
        QuestConfigLayers,
        mergeConfigLayers,
        questConfigSection;
export 'src/pom/pom_runtime.dart' show PomRuntime;
export 'src/pom/queue.dart'
    show
        InboxResult,
        PomQueue,
        RunningStateFileChange,
        RunningStateWatch,
        queueEntryFileName,
        queueEntrySchemaLine,
        queueEntrySuffix,
        queueFileHost,
        queueFilePart,
        queueFilePrefix,
        queueFileStamp,
        queueInboxFileName,
        queueInboxSuffix,
        queueSettingsFile,
        staleInboxClaim,
        unclaimedInboxName;
export 'src/pom/record_files.dart'
    show
        RecordCodec,
        RecordCreate,
        RecordFormat,
        RecordProblem,
        RecordRead,
        RecordWriteResult,
        editRecordFile,
        readRecordFile,
        readRecordText,
        textRevision,
        writeFileAtomic;
export 'src/pom/sessions_and_variables.dart'
    show
        ChatVariableSource,
        LocalStateKind,
        PomMachineState,
        PomSessions,
        builtInChatVariables,
        chatVariableChangeLogMax,
        defaultChatRun,
        sessionNamePattern,
        sessionSuffix;
export 'src/pom/todo_edit.dart'
    show
        PomEditException,
        pomBlockedByChange,
        pomNoteChange,
        pomPlanRelocation,
        pomProcessOf,
        pomProcessPositionChange,
        pomTodoFileKeyWith,
        pomTodoMapWith,
        pomTodoTextWith;
export 'src/pom/todo_file_name.dart'
    show PomTodoFileKind, PomTodoFileName, PomTodoSibling, kTodoFileSuffix;
export 'src/pom/todo_file_read.dart'
    show PomProblem, PomSeverity, PomTodoFile, refusedTodoField;
export 'src/pom/todo_text_read.dart'
    show TodoParseError, decodeTodoBytes, parseTodoYaml, plainYaml, todosOf;
export 'src/pom/yaml_document_edit.dart'
    show
        YamlDocumentEdit,
        YamlDocumentEditException,
        editJsonValue,
        editYamlDocument,
        jsonOfValue,
        mergeYamlDocument,
        pathOfPointer,
        pointerOf,
        renderYamlDocument,
        sameJsonValue;
