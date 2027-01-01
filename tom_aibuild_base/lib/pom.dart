/// The POM — the Tom AI Object Model of a Tom root's `_ai` folder — in
/// Dart: its todo part, read tolerantly in every todo file kind and written
/// through `tom_todo_model`'s codec (atomic write, re-read check, the
/// `blocking` sync across quests, process positions inside the todo); its
/// records, process definitions, roles and aspects (document edit), the
/// quest configuration (the lock protocol), the Q&A journal and host trail
/// (append only), the Q&A trail (one atomic file per entry), memory and
/// reviews ([PomRecords]).
library;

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
export 'src/pom/markdown_headers.dart'
    show
        documentHeaderLineOf,
        editDocumentHeader,
        editShortDescription,
        parseDocumentHeader,
        parseShortDescription,
        shortDescriptionLineOf;
export 'src/pom/pom.dart'
    show Pom, PomFileChange, PomTodoCorpus, PomTodoHit, PomWriteResult;
export 'src/pom/pom_records.dart'
    show
        PomCodecs,
        PomRecords,
        QuestConfigLayers,
        mergeConfigLayers,
        questConfigSection;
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
