module SearchHelper
  # Maps a recordable type to a nav-icon key (ISC-176 "icône d'outil") and an
  # i18n tool label. Falls back to the generic external-link icon.
  RECORDABLE_ICON = {
    "Message" => "message_board", "MessageBoard" => "message_board", "Comment" => "message_board",
    "Todo" => "todoset", "Todolist" => "todoset", "TodoGroup" => "todoset", "Todoset" => "todoset",
    "Card" => "card_table", "CardColumn" => "card_table", "CardTable" => "card_table",
    "Document" => "vault", "Upload" => "vault", "CloudLink" => "vault", "Vault" => "vault",
    "ScheduleEntry" => "schedule", "Schedule" => "schedule",
    "Question" => "questionnaire", "Answer" => "questionnaire", "Questionnaire" => "questionnaire",
    "Campfire" => "campfire",
    "RetrospectiveBoard" => "retrospective", "Retrospective" => "retrospective", "RetroNote" => "retrospective",
    "ParticipantList" => "participant_list", "Participant" => "participant_list", "ParticipantCategory" => "participant_list",
    "Palette" => "palette", "PaletteItem" => "palette",
    "Concept" => "plan", "Patch" => "plan", "PatchItem" => "plan", "CanvasFeature" => "plan", "PlantMarker" => "plan",
    "SketchLayer" => "plan",
    "PhaseTransition" => "schedule",
    "Annotation" => "message_board",
    "DesignVersion" => "plan",
    # 7b.4-V1.x T1 — l'amont : ce qui s'observe avant de dessiner.
    "SiteAnalysis" => "reporting", "MethodologyItem" => "todoset",
    "Interview" => "questionnaire", "ObservationNote" => "plan", "SoilSample" => "reporting",
    # T3 (D7) — le devis du projet design.
    "Quote" => "reporting", "QuoteLine" => "reporting",
    # T9 — le suivi de vie du jardin après plantation.
    "PlantRecord" => "plan", "Intervention" => "schedule", "FollowUpVisit" => "schedule",
    "Contact" => "participant_list",
    "Inbox" => "inbox", "InboxForward" => "inbox",
    # Cinq types n'avaient PAS d'icône. `nav_icon` retombe en silence sur
    # « external_link » : une feuille d'heures ou un document pédagogique
    # s'affichait donc, dans les résultats de recherche, avec la flèche d'un lien
    # vers un autre site. Le même piège que dans l'aperçu du coffre.
    "Timesheet" => "calendar",
    "HillChartSnapshot" => "reporting",
    "SessionFeedback" => "comment",
    "TrainingDocument" => "document",
    "TrainingPack" => "folder",
    # ISC-1136 — une demande du Terranova Builder. La boussole : elle dit où le
    # produit devrait aller, ce qui est exactement sa fonction.
    "BuilderRequest" => "compass",
    # ISC-931 — le rattachement d'une photo. La PHOTO et non le plan : ce qui
    # distingue cette ligne d'un marqueur, dans une liste qui mélange les types,
    # c'est qu'elle parle d'une image.
    "WorksitePhotoLink" => "photo",
    # #1326 — la carte publique d'un plan. Le GLOBE et non le plan : dans une
    # liste qui mélange les types, ce qui distingue cette ligne d'une version,
    # c'est qu'elle est lisible par le monde entier.
    "PlanPublication" => "globe",
    # 2026-10-24 — le Playbook : un chapitre est un dossier, une page un document.
    "PlaybookChapter" => "folder",
    "PlaybookPage" => "document"
  }.freeze

  # #1030 — le repli est « record », une fiche neutre, et non plus
  # « external_link ». Un type non prévu se rendait avec la flèche d'un lien vers
  # un autre site : un glyphe qui ment sur ce qu'on regarde. `recordable_presentation_test`
  # garantit qu'aucun type de la spine n'y tombe ; ce repli-ci est le filet du
  # jour où quelqu'un ajoute un recordable sans passer par la porte.
  def recordable_icon(recordable_type, size: 16, css: "text-loam-400")
    nav_icon(RECORDABLE_ICON[recordable_type.to_s] || "record", size: size, css: css)
  end

  def recordable_label(recordable_type)
    t("search.types.#{recordable_type.to_s.underscore}", default: recordable_type.to_s.titleize)
  end

  # Highlighted excerpt around the query (ISC-176 "extrait avec terme surligné").
  # Pulls plain text from the recording's title and (if present) its rich-text
  # body, then wraps query hits in <mark>. HTML-escaped — only the <mark> is raw.
  # Le CONTENANT d'un résultat, quand il en a un qui n'est pas déjà l'outil : la
  # liste d'une tâche, la colonne d'une carte, le tableau d'une colonne. Deux
  # tâches « Commander le paillage » dans deux listes différentes s'affichaient
  # avec le même titre, le même type, le même projet, le même auteur et la même
  # date — rigoureusement indiscernables.
  #
  # nil quand le parent EST la racine de l'outil (un message sous son message
  # board n'apprend rien : le type le dit déjà).
  def search_holder_label(recording)
    parent = recording.parent
    return nil if parent.nil? || parent == recording.root_recording
    parent.title.presence
  end

  def search_excerpt(recording, query, length: 160)
    body = recording.recordable.respond_to?(:body) ? recording.recordable.body : nil
    text = body&.to_plain_text.presence || recording.title.to_s
    excerpt = search_plain_excerpt(text, query, length: length)
    return "" if excerpt.blank?

    highlight(excerpt, query, highlighter: '<mark class="rounded bg-humus-100 px-0.5 text-loam-900">\1</mark>')
  end

  # #801 — le même extrait, pour un texte NU : une ligne de chat ou un message de
  # ping n'est pas un recording, mais on le lit de la même façon — fenêtre centrée
  # sur le mot trouvé, terme surligné. La fenêtre et le surlignage vivent déjà
  # ici : les recopier aurait fait deux extraits qui divergent.
  def search_text_excerpt(text, query, length: 160)
    excerpt = build_excerpt(text.to_s, query, length)
    return "" if excerpt.blank?

    highlight(excerpt, query, highlighter: '<mark class="rounded bg-humus-100 px-0.5 text-loam-900">\1</mark>')
  end

  # v2 : la même fenêtre, en texte nu, pour l'API (l'app web surligne elle-même).
  def search_plain_excerpt(text, query, length: 160)
    build_excerpt(text, query, length)
  end

  private

  # Center a window of text on the first query hit so the highlighted term is
  # visible even in long bodies.
  def build_excerpt(text, query, length)
    text = text.to_s.squish
    return text if text.length <= length || query.blank?

    idx = text.downcase.index(query.to_s.downcase)
    return text.truncate(length) if idx.nil?

    start = [ idx - length / 3, 0 ].max
    slice = text[start, length]
    (start.positive? ? "…#{slice}" : slice) + (start + length < text.length ? "…" : "")
  end
end
