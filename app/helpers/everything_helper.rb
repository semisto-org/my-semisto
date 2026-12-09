module EverythingHelper
  # Recordable types qui ont une page dédiée clée par l'id du Recording (voir
  # `config/routes.rb`). Basecamp art. 1162 : chaque ligne d'une liste est un
  # lien vers SON élément, pas vers le projet qui l'héberge.
  #
  # Cette table a longtemps porté six entrées alors que dix-neuf outils avaient
  # déjà leur page : chaque outil livré ajoutait sa route et oubliait la table,
  # et l'oubli était invisible — le repli « lien vers le projet » marche toujours,
  # il est juste faux. L'événement (`ScheduleEntry`), dont la page a été livrée
  # la veille, y est resté absent le temps d'un jour. D'où `NOT_DEEP_LINKED` et
  # la probe : tout type doit figurer dans l'une des deux tables, ce qui force à
  # décider — et à écrire pourquoi quand la réponse est « non ».
  DEEP_LINKED_TYPES = {
    # ISC-1136 — une demande du Terranova Builder mène à SA fiche, depuis
    # l'activité, la recherche, « Hey ! » et La totale. Sa page vit sous la
    # lentille (`/builder/requests/:id`) et non à la racine : c'est la première
    # entrée de cette table dans ce cas, et la probe de complétude lit désormais
    # la ROUTE du helper plutôt que le nom du contrôleur.
    "BuilderRequest"    => :builder_request_path,
    "Campfire"          => :campfire_path,
    "Card"              => :card_path,
    "CardColumn"        => :card_column_path,
    "CardTable"         => :card_table_path,
    "CloudLink"         => :cloud_link_path,
    "Document"          => :document_path,
    "HillChartSnapshot" => :hill_chart_snapshot_path,
    "Inbox"             => :inbox_path,
    "InboxForward"      => :inbox_forward_path,
    "Message"           => :message_path,
    "MessageBoard"      => :message_board_path,
    "Palette"           => :palette_path,
    "PlaybookChapter"   => :playbook_chapter_path, # 2026-10-24 — le Playbook
    "PlaybookPage"      => :playbook_page_path,
    "Quote"             => :quote_path, # V1.x T3 — page canonique, redirige sous son design
    "ParticipantList"   => :participant_list_path,
    "Concept"           => :concept_path,
    "Todolist"          => :todolist_path, # T-k — la page de liste existe
    "Question"          => :question_path,
    "Questionnaire"     => :questionnaire_path,
    "RetrospectiveBoard" => :retrospective_board_path, # 2026-10-27 — l'outil Rétrospective
    "Retrospective"     => :retrospective_path,
    "RetroNote"         => :retro_note_path, # redirige vers sa rétro, à l'ancre du post-it
    "Schedule"          => :schedule_path,
    "ScheduleEntry"     => :schedule_entry_path,
    # ISC-39 — les rapports listent du travail : envoyer un « Overdue to-dos »
    # vers la page du projet ferait perdre l'élément qu'on venait consulter.
    "Todo"              => :todo_path,
    "Todoset"           => :todoset_path,
    "Upload"            => :upload_path,
    "Vault"             => :vault_path
  }.freeze

  # Types qui n'ont volontairement PAS de lien profond, avec la raison. Sans
  # cette table, « absent » et « décidé absent » seraient indiscernables.
  NOT_DEEP_LINKED = {
    "Answer"              => "vit dans son questionnaire",
    "Comment"             => "vit dans le recording commenté",
    "Contact"             => "sa fiche Contacto est clée par l'id du contact, pas du recording (voir activity_item_path)",
    "PaletteItem"         => "vit dans sa palette",
    "Participant"         => "pas de page dédiée : la fiche vit dans sa liste",
    "ParticipantCategory" => "route clée par l'id du recordable, pas du recording",
    "PlantMarker"         => "vit sur son plan",
    "WorksitePhotoLink"   => "vit dans la visionneuse de l'album et sur la fiche de ce qu'il montre",
    "PhaseTransition"     => "vit sur sa fiche design",
    "Annotation"          => "vit sur son plan",
    "DesignVersion"       => "vit dans la timeline de son plan",
    "PlanPublication"     => "vit dans la timeline de son plan (et sur la carte publique qu'elle sert)",
    "Patch"               => "vit sur le canvas de sa scène Concept",
    "PatchItem"           => "vit dans la composition de son patch",
    "CanvasFeature"       => "vit sur le canvas de sa scène Concept",
    "SketchLayer"         => "vit sur le canvas de sa scène Concept",
    "SiteAnalysis"        => "vit sur la page Analyse de son design",
    "MethodologyItem"     => "vit dans la trame méthodologique de son design",
    "Interview"           => "vit sur la page Analyse de son design",
    "ObservationNote"     => "vit dans les observations de son design",
    "SoilSample"          => "vit dans les échantillons de sol de son design",
    "QuoteLine"           => "ligne d'un devis : elle se lit dans son devis",
    "PlantRecord"         => "vit dans le registre de suivi de son design",
    "Intervention"        => "vit dans le journal de suivi de son design",
    "FollowUpVisit"       => "vit dans le journal de suivi de son design",
    "SessionFeedback"     => "vit dans sa séance",
    "Todolist"            => "se consulte dans son outil To-dos ; pas de route GET à elle",
    "TodoGroup"           => "conteneur DANS une liste : il se lit là où il vit, pas sur une page à lui",
    "Timesheet"           => "vit dans la feuille de temps de son porteur",
    "TrainingDocument"    => "vit dans son pack de formation",
    "TrainingPack"        => "consulté depuis son activité Academio"
  }.freeze

  # Best in-context destination for a recording on the Everything page: its own
  # show page when one exists, otherwise its project (Basecamp art. 1162 — every
  # item links back into its project).
  def everything_item_path(recording)
    helper = DEEP_LINKED_TYPES[recording.recordable_type]
    helper ? public_send(helper, recording) : project_path(recording.bucket)
  end

  # Le même endroit, en absolu. Un email quitte l'application : ses liens ne
  # peuvent pas être relatifs. Dérivé de la MÊME table, pour qu'un type ajouté
  # au deep-link soit joignable des deux côtés sans qu'on y repense.
  #
  # Quand l'écran React de l'élément existe (`LienV2`), le mail y mène : la
  # personne arrive dans l'app v2, pas sur la page v1 qu'on retire écran par
  # écran. Les autres types gardent leur page v1.
  def everything_item_url(recording)
    react = LienV2.app_url_path(recording)
    return "#{root_url.chomp('/')}#{react}" if react

    helper = DEEP_LINKED_TYPES[recording.recordable_type]
    helper ? public_send(helper.to_s.sub(/_path\z/, "_url"), recording) : project_url(recording.bucket)
  end

  # i18n tool label for a section key (everything.tools.*), falling back to the
  # humanized key so a missing translation never blanks the section.
  def everything_tool_label(key)
    t("everything.tools.#{key}", default: key.to_s.titleize)
  end
end
