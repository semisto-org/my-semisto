require "test_helper"
require "tempfile"

# Étape structurel — Legacy::StructurelImporter + sous-importeurs
# Legacy::Structurel::*. Données legacy SYNTHÉTIQUES inline (mêmes noms de
# colonnes que le snapshot prod ; les pré-jointures de l'extracteur —
# event_type_label, service_type_label — sont posées sur les lignes).
class LegacyStructurelImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2023-05-10 09:30:00")
  LEGACY_UPDATED = Time.zone.parse("2024-11-02 17:45:00")

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @hub.ensure_default_poles!
  end

  def importer(member_overrides: {}, member_email_overrides: {})
    Legacy::StructurelImporter.new(hub: @hub, creator: @creator,
                                   member_overrides: member_overrides,
                                   member_email_overrides: member_email_overrides)
  end

  def hq = @hub.hq_project

  # --- Lignes legacy synthétiques ------------------------------------------

  def guild_row(overrides = {})
    { id: 1, name: "Infrastructure digitale", color: "indigo", guild_type: "network",
      description: "<p>Développement et maintenance des outils numériques</p>", notes: nil,
      leader_id: nil, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def guild_document_row(overrides = {})
    { id: 1, guild_id: 1, name: "Charte de la guilde", tags: [ "gouvernance", "référence" ],
      uploaded_by_id: 26, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def pole_project_row(overrides = {})
    { id: 1, name: "Syllabus du cursus", pole: "academy", status: "En cours",
      description: "Rédiger le syllabus complet", notes: "Priorité rentrée",
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def membership_row(overrides = {})
    { id: 1, projectable_type: "Guild", projectable_id: 1, member_id: 26, role: "member",
      is_paid: false, pinned_at: LEGACY_CREATED, last_visited_at: LEGACY_UPDATED,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def task_list_row(overrides = {})
    { id: 1, taskable_type: "PoleProject", taskable_id: 1, name: "Kickoff", position: 2,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def task_row(overrides = {})
    { id: 1, task_list_id: 1, name: "Écrire le plan", status: "completed",
      completed_at: LEGACY_UPDATED, completed_by_id: 26, assignee_id: 26,
      due_date: Date.new(2024, 9, 1), description: "Plan détaillé", notes: "Voir Notion",
      position: 1, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def action_row(overrides = {})
    { id: 1, name: "Relancer le fournisseur", status: "En attente", action_type: nil,
      assignee_name: nil, due_date: nil, parent_id: nil, position: 0,
      task_list_id: nil, guild_id: nil, pole_project_id: nil, training_id: nil,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def event_row(overrides = {})
    { id: 1, title: "Réunion collective", start_date: Time.zone.parse("2024-03-18 09:00:00"),
      end_date: Time.zone.parse("2024-03-18 12:00:00"), all_day: false, location: "Yvoir",
      description: "Ordre du jour :\nrentrée", event_type_label: "Réunion",
      projectable_type: nil, projectable_id: nil,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def post_row(overrides = {})
    { id: 1, projectable_type: "Guild", projectable_id: 1, title: "Annonce de rentrée",
      body: "<p>test des messages de projet</p>", author_id: 26,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def album_row(overrides = {})
    { id: 1, title: "Favoris", description: "Photos utiles pour la comm'",
      albumable_type: nil, albumable_id: nil, status: "active",
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def media_item_row(overrides = {})
    { id: 1, album_id: 1, caption: "", media_type: "image", width: 4032, height: 3024,
      taken_at: Time.zone.parse("2025-06-01 14:00:00"), device_make: "Apple",
      device_model: "iPhone 12", uploaded_by: "team", exif_data: {},
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def idea_list_row(overrides = {})
    { id: 1, name: "Ideas", description: "Nouvelles idees",
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def idea_item_row(overrides = {})
    { id: 1, idea_list_id: 1, title: "Des autocollants pour nos laptops", votes: 1,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def timesheet_row(overrides = {})
    { id: 1, member_id: "eric-renaux", member_name: "Eric Renaux", date: Date.new(2024, 4, 2),
      hours: 3.5, mode: "semos", billed: false, details: "Relevé terrain", description: nil,
      phase: nil, service_type_label: "Design", travel_km: 0, event_id: nil,
      projectable_type: nil, projectable_id: nil,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def full_args
    { guilds: [ guild_row ], guild_documents: [ guild_document_row ],
      pole_projects: [ pole_project_row, pole_project_row(id: 2, name: "Leaflet", pole: nil, status: "Terminé") ],
      project_memberships: [ membership_row ],
      task_lists: [ task_list_row ], tasks: [ task_row ],
      actions: [
        action_row(id: 1, task_list_id: 1, status: "Terminé"),
        action_row(id: 2, pole_project_id: 1, name: "Corriger le sommaire", assignee_name: "Eric Renaux"),
        action_row(id: 3, name: "Action orpheline", status: "Annulé"),
        action_row(id: 4, pole_project_id: 1, parent_id: 2, name: "Sous-action")
      ],
      events: [ event_row ], posts: [ post_row ],
      albums: [ album_row ], album_media_items: [ media_item_row ],
      idea_lists: [ idea_list_row ], idea_items: [ idea_item_row ],
      timesheets: [ timesheet_row, timesheet_row(id: 2, projectable_type: "PoleProject", projectable_id: 1, mode: "billed", phase: "Pré-design") ] }
  end

  # --- Aides ----------------------------------------------------------------

  def ref(table, id) = LegacyRef.for(table, id)&.new_record

  def create_linked_member!(legacy_id: 26, name: "Eric Renaux", email: "eric@example.org", with_user: true)
    member = Member.create!(name: name, email: email, locale: "fr")
    member.promote_to_user!(password: "mot-de-passe-costaud") if with_user
    LegacyRef.link!("members", legacy_id, member)
    member
  end

  # --- 1. Chaîne complète ----------------------------------------------------

  test "importe la chaîne structurel complète et chaîne via LegacyRef" do
    create_linked_member!
    importer.run(**full_args)
    eric = ref("members", 26).user

    # guild → Project kind: circle (ISA L.612), couleur hex, description sans HTML.
    guild = ref("guilds", 1)
    assert_equal "circle", guild.kind
    assert_equal @hub, guild.hub
    assert_equal "#6366f1", guild.color
    assert_equal "Développement et maintenance des outils numériques", guild.description.to_plain_text
    %w[message_board todoset vault schedule campfire].each do |kind|
      assert guild.tools.exists?(kind: kind), "outil #{kind} manquant sur le cercle"
    end

    # guild_document → Document (métadonnées) dans le vault du cercle.
    doc = ref("guild_documents", 1)
    assert_equal "Charte de la guilde", doc.recording.title
    assert_equal guild.tools.find_by(kind: "vault").root_recording, doc.recording.parent
    assert_includes doc.body.to_s, "gouvernance, référence"
    assert_includes doc.body.to_s, "Eric Renaux"
    assert_includes doc.body.to_s, "Binaire à rapatrier"

    # pole_project → Project circle rattaché à son Pole, statuts FR mappés.
    pole_project = ref("pole_projects", 1)
    assert_equal "circle", pole_project.kind
    assert_equal "academy", pole_project.pole.canonical_key
    assert_equal "active", pole_project.status
    assert pole_project.time_tracking_enabled?
    assert_equal "Rédiger le syllabus complet\nPriorité rentrée", pole_project.description.to_plain_text # 2 blocs Trix
    assert_nil ref("pole_projects", 2).pole
    assert_equal "archived", ref("pole_projects", 2).status

    # project_membership (porteur Guild) → ProjectMembership, épinglage → étoile.
    membership = ref("project_memberships", 1)
    assert_equal guild, membership.project
    assert_equal eric, membership.user
    assert membership.starred
    assert_equal LEGACY_UPDATED, membership.last_visited_at

    # task_list → Todolist dans le todoset du porteur (installé au besoin).
    list = ref("task_lists", 1)
    assert_equal pole_project.tools.find_by(kind: "todoset").root_recording, list.recording.parent
    assert_equal "Kickoff", list.recording.title
    assert_equal 2, list.recording.position

    # task → Todo coché (statut completed), notes riches, assignation.
    todo = ref("tasks", 1)
    assert todo.completed
    assert_equal LEGACY_UPDATED, todo.completed_at
    assert_equal eric, todo.completer
    assert_equal Date.new(2024, 9, 1), todo.due_on
    assert_equal list.recording, todo.recording.parent
    assert_includes todo.notes.to_s, "Plan détaillé"
    assert_includes todo.notes.to_s, "Voir Notion"
    assert todo.todo_assignments.exists?(user: eric)

    # actions → Todos multi-porteurs : liste legacy / liste de repli / HQ.
    in_list = ref("actions", 1)
    assert_equal list.recording, in_list.recording.parent
    assert in_list.completed # « Terminé »

    fallback = ref("actions", 2)
    assert_equal "Actions importées", fallback.recording.parent.title
    assert_equal pole_project, fallback.recording.bucket
    assert fallback.todo_assignments.exists?(user: eric) # assignee_name résolu par nom

    orphan = ref("actions", 3)
    assert_equal hq, orphan.recording.bucket
    assert orphan.completed # « Annulé » = clos…
    assert_includes orphan.notes.to_s, "Annulé" # … mais consigné

    child = ref("actions", 4)
    # #649 — la hiérarchie legacy donne un GROUPE-entité, plus une chaîne :
    # l'action parente devient un `TodoGroup` de la liste, et l'enfant y naît.
    groupe = child.recording.parent
    assert_equal "TodoGroup", groupe.recordable_type
    assert_equal "Corriger le sommaire", groupe.title
    assert_equal "Todolist", groupe.parent.recordable_type, "le groupe vit dans la liste"

    # event → ScheduleEntry du HQ (porteur NULL), type en tête des notes.
    entry = ref("events", 1)
    assert_equal hq, entry.recording.bucket
    assert_equal hq.tools.find_by(kind: "schedule").root_recording, entry.recording.parent
    assert_equal Time.zone.parse("2024-03-18 09:00:00"), entry.starts_at
    assert_equal "Yvoir", entry.location
    assert_not entry.all_day
    assert_includes entry.notes.to_s, "Type"
    assert_includes entry.notes.to_s, "Réunion"
    assert_includes entry.notes.to_s, "Ordre du jour"

    # post → Message au message_board du porteur, auteur legacy = creator.
    message = ref("posts", 1)
    assert_equal guild, message.recording.bucket
    assert_equal guild.tools.find_by(kind: "message_board").root_recording, message.recording.parent
    assert_equal eric, message.recording.creator
    assert_includes message.body.to_s, "test des messages de projet"

    # album (sans porteur) → dossier Vault du HQ + « À propos » + média-métadonnées.
    folder = ref("albums", 1)
    assert_instance_of Vault, folder
    assert_equal hq.tools.find_by(kind: "vault").root_recording, folder.recording.parent
    assert_equal "Favoris", folder.recording.title
    a_propos = folder.recording.children.find_by(recordable_type: "Document", title: "À propos de l'album")
    assert_includes a_propos.recordable.body.to_s, "Photos utiles"

    media = ref("album_media_items", 1)
    assert_equal folder.recording, media.recording.parent
    assert_equal "Média #1", media.recording.title
    assert_includes media.body.to_s, "4032 × 3024 px"
    assert_includes media.body.to_s, "Apple iPhone 12"
    assert_includes media.body.to_s, "Binaire à rapatrier"

    # idea_list/idea_item → Todolist + Todo du HQ, votes consignés.
    brainstorm = ref("idea_lists", 1)
    assert_equal hq.tools.find_by(kind: "todoset").root_recording, brainstorm.recording.parent
    assert_includes brainstorm.description.to_s, "Nouvelles idees"
    idea = ref("idea_items", 1)
    assert_equal brainstorm.recording, idea.recording.parent
    assert_includes idea.notes.to_s, "Votes"

    # timesheets racine : orpheline → HQ ; portée → projet ; slug résolu ;
    # mode semos → non facturable ; phase vide → libellé de prestation.
    orphan_hours = ref("timesheets", 1)
    assert_equal hq, orphan_hours.recording.bucket
    assert_equal eric, orphan_hours.user
    assert_not orphan_hours.billable
    assert_equal "Design", orphan_hours.phase
    assert_equal "Relevé terrain", orphan_hours.description
    assert hq.reload.time_tracking_enabled?

    carried_hours = ref("timesheets", 2)
    assert_equal pole_project, carried_hours.recording.bucket
    assert carried_hours.billable
    assert_equal "Pré-design", carried_hours.phase # la phase legacy gagne…
    assert_includes carried_hours.description, "Prestation : Design" # … le libellé est préservé
  end

  test "timestamps legacy posés à la création (cercle, todo, heures)" do
    create_linked_member!
    importer.run(**full_args)
    assert_equal LEGACY_CREATED, ref("guilds", 1).created_at
    assert_equal LEGACY_UPDATED, ref("guilds", 1).updated_at
    assert_equal LEGACY_CREATED, ref("tasks", 1).created_at
    assert_equal LEGACY_CREATED, ref("timesheets", 1).created_at
  end

  # --- 2. Idempotence : rejeu × 2 = zéro doublon -----------------------------

  test "rejeu × 2 = zéro doublon sur toute la chaîne" do
    create_linked_member!
    imp = importer
    imp.run(**full_args)

    assert_no_difference [ -> { Project.count }, -> { Recording.count }, -> { Todolist.count },
                           -> { Todo.count }, -> { TodoAssignment.count }, -> { Document.count },
                           -> { Vault.count }, -> { ScheduleEntry.count }, -> { Message.count },
                           -> { ProjectMembership.count }, -> { Timesheet.count }, -> { Tool.count },
                           -> { LegacyRef.count } ] do
      summary = imp.run(**full_args)
      assert_equal 0, summary.values.sum { |r| r[:created] }
    end
  end

  test "une action miroir d'une task (même titre, même projet) n'est PAS composée" do
    # Le legacy portait les mêmes items dans `tasks` (natif, FK assignee) ET
    # `actions` (import Notion, assignee par nom) — constaté par Michael au smoke
    # du 2026-07-06 : 205 doublons dans la DB de build. La version tasks gagne.
    imp = importer
    imp.run(
      pole_projects: [ pole_project_row ],
      task_lists: [ task_list_row ],
      tasks: [ task_row(name: "Écrire le plan") ],
      actions: [ action_row(id: 9, name: "  écrire LE plan ", task_list_id: 1) ] # même item, casse/espaces différents
    )

    twins = Recording.where(recordable_type: "Todo").select { |r| r.title.to_s.strip.downcase == "écrire le plan" }
    assert_equal 1, twins.size, "le miroir actions#9 ne doit pas créer de second Todo"
    assert_not LegacyRef.for("actions", 9), "pas de LegacyRef pour le miroir (re-skippé au rejeu, jamais lié)"
    assert_equal 1, imp.action_importer.mirrored_tasks
  end

  # --- 3. Non résolus + healing ---------------------------------------------

  test "membre sans User → adhésion différée, réparée au rejeu (healing)" do
    member = create_linked_member!(with_user: false)
    imp = importer
    assert_no_difference -> { ProjectMembership.where.not(user: User.nova).count } do
      imp.run(guilds: [ guild_row ], project_memberships: [ membership_row ])
    end
    assert LegacyUnresolvedRef.exists?(from_table: "project_memberships", target_table: "members")
    assert_nil LegacyRef.for("project_memberships", 1)

    member.promote_to_user!(password: "mot-de-passe-costaud")
    imp.run(guilds: [ guild_row ], project_memberships: [ membership_row ])
    assert_equal member.user, ref("project_memberships", 1).user
  end

  test "porteur pas encore importé (Academy::Training) → différé et loggé" do
    imp = importer
    assert_no_difference -> { Todolist.count } do
      imp.run(task_lists: [ task_list_row(taskable_type: "Academy::Training", taskable_id: 55) ])
    end
    assert LegacyUnresolvedRef.exists?(
      from_table: "task_lists", target_table: "academy_trainings", target_legacy_id: "55"
    )
  end

  # Arbitrage Michael 2026-07-07 : membre irrésolu → import en fallback tracé
  # (créateur + marqueur), guérison au rejeu quand la surcharge arbitre.
  test "slug ambigu → import en fallback tracé ; la surcharge STRUCTUREL_MEMBER_MAP guérit au rejeu" do
    create_linked_member!(legacy_id: 26, name: "Michael Brasseur", email: "mh@example.org")
    Member.create!(name: "Michael Collignon", email: "md@example.org", locale: "fr")

    assert_difference -> { Timesheet.count }, 1 do
      importer.run(timesheets: [ timesheet_row(member_id: "michael", member_name: "") ])
    end
    ts = ref("timesheets", 1)
    assert_match(/\A\[Membre legacy non rattaché : michael\]/, ts.description)

    assert_no_difference -> { Timesheet.count } do
      importer(member_overrides: { "michael" => "26" })
        .run(timesheets: [ timesheet_row(member_id: "michael", member_name: "") ])
    end
    ts.reload
    assert_equal ref("members", 26).user, ts.user
    assert_no_match(/Membre legacy non rattaché/, ts.description.to_s)
  end

  # 2026-08-20 — le MEMBER-MAP validé n'était branché QUE sur l'importeur
  # d'actions : 402 des 426 lignes du compte de Michael en prod étaient des heures
  # d'autres membres, faute d'arbitrage. Le map doit atteindre les HEURES aussi.
  test "MEMBER-MAP : slug ambigu arbitré par email → heures attribuées, et guérison au rejeu" do
    brasseur = michael_homonyms!
    row = timesheet_row(member_id: "michael", member_name: "")

    importer.run(timesheets: [ row ]) # run 1 — sans map : ambigu → créateur + marqueur
    ts = ref("timesheets", 1)
    assert_equal @creator, ts.user
    assert_match(/\A\[Membre legacy non rattaché : michael\]/, ts.description)

    importer(member_email_overrides: { "michael" => "m.brasseur@exemple.org" })
      .run(timesheets: [ row ]) # run 2 — le map arbitre → guérison en place
    ts.reload
    assert_equal brasseur.user, ts.user
    assert_no_match(/Membre legacy non rattaché/, ts.description.to_s)
    assert_equal "#{brasseur.user.full_name} — #{row[:hours]} h", ts.recording.title # #1063 — registre : nom complet
  end

  # Un membre RÉSOLU mais SANS compte Terranova retombe quand même sur le
  # créateur : la chaîne finit sur `member&.user`. C'est le cas d'Arnaud Leroux
  # en prod — le map n'y peut rien, il faut créer le compte.
  test "membre résolu mais sans compte Terranova → fallback tracé malgré le map" do
    Member.create!(name: "Coralie Morelle", email: "coralie@example.org", locale: "fr") # sans promote_to_user!

    importer(member_email_overrides: { "coralie-morelle" => "coralie@example.org" })
      .run(timesheets: [ timesheet_row(member_id: "coralie-morelle", member_name: "") ])

    ts = ref("timesheets", 1)
    assert_equal @creator, ts.user
    assert_match(/Membre legacy non rattaché/, ts.description)
  end

  test "deux adhésions legacy (deux rôles) → une seule ProjectMembership" do
    create_linked_member!
    importer.run(guilds: [ guild_row ], project_memberships: [
      membership_row(id: 1, role: "member"), membership_row(id: 2, role: "project-manager")
    ])
    assert_equal ref("project_memberships", 1), ref("project_memberships", 2)
  end

  # --- 4. MEMBER-MAP : arbitrage de `actions.assignee_name` par email ---------

  def michael_homonyms!
    brasseur = Member.create!(name: "Michael Brasseur", email: "m.brasseur@exemple.org", locale: "fr")
    brasseur.promote_to_user!(password: "mot-de-passe-costaud")
    Member.create!(name: "Michael Collignon", email: "md@example.org", locale: "fr") # homonyme → nom seul ambigu
    brasseur
  end

  test "MemberMap.load : clés paramétrées → email ; valeur vide ignorée ; fichier absent → {}" do
    file = Tempfile.new([ "member_map", ".yml" ])
    file.write(%(---\n"Michael": m.brasseur@exemple.org\n"Eric Renaux": e.renaux@exemple.org\n"Vide":\n))
    file.close
    map = Legacy::Structurel::MemberMap.load(file.path)
    assert_equal "m.brasseur@exemple.org", map["michael"]
    assert_equal "e.renaux@exemple.org", map["eric-renaux"]
    assert_not map.key?("vide")
    assert_equal({}, Legacy::Structurel::MemberMap.load("/n/existe/pas.yml"))
  ensure
    file&.unlink
  end

  # Dépôt public : le MEMBER-MAP réel vit hors du dépôt, plus de test sur son contenu.

  test "assignee ambigu MAPPÉ → résolu par email (tranche l'homonymie)" do
    brasseur = michael_homonyms!
    importer(member_email_overrides: { "michael" => "m.brasseur@exemple.org" })
      .run(actions: [ action_row(id: 5, name: "Rédiger le bilan", assignee_name: "Michael") ])

    todo = ref("actions", 5)
    assert todo.todo_assignments.exists?(user: brasseur.user)
    assert_not LegacyUnresolvedRef.exists?(from_table: "actions", from_legacy_id: "5")
  end

  test "assignee NON mappé et introuvable → reste en texte (non résolu)" do
    importer(member_email_overrides: { "michael" => "m.brasseur@exemple.org" })
      .run(actions: [ action_row(id: 6, name: "Contacter le juriste", assignee_name: "John Cooper") ])

    todo = ref("actions", 6)
    assert_empty todo.todo_assignments
    assert LegacyUnresolvedRef.exists?(
      from_table: "actions", target_table: "members", target_legacy_id: "John Cooper"
    )
  end

  test "map vide (fichier absent) → import OK, assignee ambigu laissé en texte" do
    michael_homonyms!
    assert_nothing_raised do
      importer(member_email_overrides: {})
        .run(actions: [ action_row(id: 7, name: "Trier la boîte mail", assignee_name: "Michael") ])
    end
    todo = ref("actions", 7)
    assert todo, "l'action est importée même sans map"
    assert_empty todo.todo_assignments
    assert LegacyUnresolvedRef.exists?(from_table: "actions", from_legacy_id: "7", target_legacy_id: "Michael")
  end

  # COMPORTEMENT AU REJEU (épinglé) : une action importée EN TEXTE (map absent)
  # SE CORRIGE au rejeu quand le map arrive — after_import_row rejoué sur la
  # cible existante (LegacyRef) crée l'assignation. La guérison est additive et
  # idempotente (aucun doublon au 3ᵉ passage).
  test "rejeu : action passée en texte → assignation créée quand le map arrive (enrich au rejeu)" do
    brasseur = michael_homonyms!
    action = action_row(id: 8, name: "Boucler le budget", assignee_name: "Michael")

    importer(member_email_overrides: {}).run(actions: [ action ]) # run 1 — ambigu → texte
    assert_empty ref("actions", 8).todo_assignments

    assert_difference -> { TodoAssignment.count }, 1 do # run 2 — map arrive → guérit
      importer(member_email_overrides: { "michael" => "m.brasseur@exemple.org" }).run(actions: [ action ])
    end
    assert ref("actions", 8).todo_assignments.exists?(user: brasseur.user)

    assert_no_difference -> { TodoAssignment.count } do # run 3 — idempotent
      importer(member_email_overrides: { "michael" => "m.brasseur@exemple.org" }).run(actions: [ action ])
    end
  end
end
