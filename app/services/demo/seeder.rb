module Demo
  # #893 — les deux projets de DÉMONSTRATION, montés dans un hub réel.
  #
  # ── Pourquoi ce service existe ───────────────────────────────────────────────
  #
  # Une démo se joue sur l'application réelle. Ce qui la rend crédible, c'est le
  # CONTENU : un projet avec « Tâche 1, Tâche 2, Tâche 3 » ne montre rien, alors
  # qu'un cursus avec ses sessions, ses inscrits et sa préparation se reconnaît
  # au premier coup d'œil par quelqu'un du métier.
  #
  # Ce qui la rend ACCEPTABLE, c'est trois garanties, chacune obtenue par
  # construction plutôt que par vigilance :
  #
  #   1. **Identifiable** — `projects.demo` en base, badge « Démo » à l'écran.
  #      Le préfixe dans le nom n'aurait pas suffi : un rapport ne lit pas les noms.
  #
  #   2. **Retirable** — tout ce qui est créé descend d'un projet (la spine
  #      détruit en cascade) SAUF les contacts, qui portent donc le même marqueur.
  #      `Demo::Teardown` n'a que ces deux portes à pousser.
  #
  #   3. **Sans contamination NI e-mail** — c'est le point le plus subtil, et il
  #      tient à une ligne : ce service ne pose JAMAIS `Current.user`. Toute la
  #      notification de l'app est déjà gardée par `Current.user` présent
  #      (`Recording#notifier_les_abonnes_du_conteneur`, `Assigning#notify_assignee`,
  #      `MentionScan`) — la garde existait pour les imports de masse, elle sert
  #      ici. Aucun e-mail n'est donc « neutralisé » : il n'y en a pas à
  #      neutraliser, et le test le prouve plutôt que de le croire.
  #
  #   Côté ARGENT, la règle est encore plus simple : ce service ne crée AUCUN
  #   `Revenue`, `Expense`, `Payment` ni devis accepté. Le CA du hub ne peut donc
  #   pas bouger — ce n'est pas un filtre, c'est une absence. Les heures pointées
  #   et les bilans par activité, eux, EXISTENT (l'issue les demande) : ils sont
  #   écartés des agrégats par `Project.hors_demo`.
  #
  # ── Dates ────────────────────────────────────────────────────────────────────
  #
  # Tout est relatif à `Date.current` au moment de la génération : la démo doit
  # rester crédible dans trois semaines, avec du passé, du présent et de l'à-venir.
  # Une date figée transforme la démo en archive au bout d'un mois.
  #
  # ── Idempotence ──────────────────────────────────────────────────────────────
  #
  # Rejouée, la génération retrouve ses projets par leur nom + leur marqueur et
  # complète ce qui manque, comme `script/conceptio_demo_seed.rb` dont elle
  # reprend le patron. Elle n'empile jamais de doublons.
  class Seeder
    FORMATION = "DÉMO — Cursus Concepteur·rice de forêts comestibles".freeze
    DESIGN    = "DÉMO — Jardin-forêt des Griants".freeze

    Result = Struct.new(:projects, :created, :existing, keyword_init: true)

    def initialize(hub:, user:)
      @hub = hub
      @user = user
      @today = Date.current
    end

    def call
      raise ArgumentError, "hub requis" if @hub.nil?
      raise ArgumentError, "utilisateur requis" if @user.nil?

      # La garde qui porte tout le reste. Si un appelant nous invoque depuis une
      # requête web, `Current.user` est posé et la génération réveillerait des
      # notifications. On lève plutôt que d'arroser silencieusement des boîtes.
      raise Erreur, "génération interdite dans une session utilisateur (Current.user posé) : " \
                    "elle enverrait des notifications. Passer par `rake demo:seed`." if Current.user

      training = monter_formation
      design = monter_design

      Result.new(projects: [ training, design ],
                 created: @cree.to_i, existing: @existant.to_i)
    end

    Erreur = Class.new(StandardError)

    private

    attr_reader :hub, :user, :today

    # ── Le projet FORMATION ────────────────────────────────────────────────────
    #
    # Un cursus qui a commencé : deux sessions passées, une la semaine prochaine,
    # deux à venir. C'est ce mélange qui fait la crédibilité — un cursus dont tout
    # est à venir ne montre ni présences, ni compte rendu, ni retard.
    def monter_formation
      project = trouver_ou_creer(FORMATION, kind: "academy", pole_key: "academy") do |p|
        p.starts_on = today - 4.months
        p.ends_on = today + 7.months
        p.academy_status = "confirmed"
        p.max_participants = 16
        p.time_tracking_enabled = true
        p.registration_mode = "closed"
      end
      decrire(project, <<~TXT)
        Cursus long de conception en forêts comestibles — 9 modules répartis sur l'année, aux 4 Sources et sur des sites-écoles en Wallonie. Chaque module alterne théorie le matin et chantier l'après-midi. Le travail de fin de cursus est un design complet, présenté devant le groupe.
      TXT

      enroler(project)
      annonces_formation(project)
      preparation_formation(project)
      sessions_formation(project)
      documents_formation(project)
      inscrits_formation(project)
      heures(project, [
        [ 3.5, today - 21, "Relecture des supports du module 4", "Préparation" ],
        [ 6.0, today - 14, "Animation du module 4 — strates et successions", "Animation" ],
        [ 2.0, today - 13, "Compte rendu et réponses aux questions du groupe", "Suivi" ],
        [ 4.5, today - 7,  "Repérage du site-école pour le module 5", "Préparation" ]
      ])
      salon(project, [
        "Le module 4 s'est très bien passé — le groupe a accroché sur les successions.",
        "Deux personnes m'ont demandé de la lecture sur les mycorhizes, j'ai posé un PDF dans Docs & Fichiers.",
        "Rappel : le module 5 est sur le site-école, pas ici. Covoiturage à organiser."
      ])
      project
    end

    # ── Le projet DESIGN ───────────────────────────────────────────────────────
    #
    # Un design de bout en bout, à l'étape où il est le plus parlant : le plan est
    # dessiné, le devis est parti, le chantier de plantation est calé. C'est là
    # qu'un design traverse le plus d'outils à la fois.
    def monter_design
      project = trouver_ou_creer(DESIGN, kind: "design", pole_key: "design_lab") do |p|
        p.starts_on = today - 3.months
        p.ends_on = today + 4.months
        p.design_phase = "detailed_design"
        p.design_area_m2 = 3200
        p.design_kind = "client"
        p.design_project_type = "prive"
        p.time_tracking_enabled = true
      end
      decrire(project, <<~TXT)
        Jardin-forêt de 32 ares sur une ancienne prairie de fauche exposée sud-est, sol limoneux battant, source en fond de parcelle. Le porteur veut nourrir sa famille, accueillir des groupes le week-end et garder une fauche tardive sur le tiers haut.
      TXT

      enroler(project)
      annonces_design(project)
      preparation_design(project)
      sessions_design(project)
      documents_design(project)
      palette_design(project)
      heures(project, [
        [ 7.0, today - 68, "Relevé de terrain, sondages à la tarière", "Relevé" ],
        [ 5.5, today - 54, "Analyse de site et carte des contraintes", "Design" ],
        [ 8.0, today - 40, "Plan de masse — version 1", "Design" ],
        [ 3.0, today - 26, "Palette végétale et chiffrage", "Offre" ],
        [ 2.5, today - 11, "Présentation au porteur et reprises", "Design" ]
      ])
      salon(project, [
        "Le porteur a validé le plan de masse, avec une réserve sur la haie nord.",
        "Il veut décaler la tonnelle de 4 m vers l'ouest pour garder la vue depuis la cuisine.",
        "Devis envoyé hier soir. Réponse attendue avant la fin du mois."
      ])
      project
    end

    # ── Les briques ────────────────────────────────────────────────────────────

    def trouver_ou_creer(name, kind:, pole_key:)
      existing = hub.projects.demos.find_by(name: name)
      if existing
        @existant = @existant.to_i + 1
        return existing
      end

      @cree = @cree.to_i + 1
      hub.projects.create!(name: name, kind: kind, creator: user, demo: true,
                           access: "all_access", status: "active",
                           pole: hub.poles.find_by(canonical_key: pole_key)) do |p|
        yield p if block_given?
      end
    end

    # Le porteur de la démo est MEMBRE de ses deux projets — sans quoi les cartes
    # ne montrent que Nova, et les projets n'apparaissent nulle part dans ses
    # listes le jour de la présentation. Aucun autre compte n'est enrôlé : ce
    # serait poser du travail fictif dans la vie de quelqu'un qui n'a rien demandé.
    def enroler(project)
      project.project_memberships.find_or_create_by!(user: user)
    end

    def decrire(project, text)
      return if project.description.present?
      project.update!(description: text.strip)
    end

    def outil(project, kind)
      project.tools.find_by(kind: kind) || project.install_tool!(kind: kind, creator: user)
    end

    # Un recordable n'est posé que s'il n'existe pas déjà sous ce titre, dans ce
    # projet, pour ce type. C'est la clé d'idempotence de tout ce fichier.
    def poser(project, type:, titre:, parent: nil, &block)
      already = project.recordings.where(recordable_type: type, title: titre).first
      return already if already

      Recording.compose!(bucket: project, creator: user, parent: parent, title: titre,
                         recordable: block.call)
    end

    def annonces_formation(project)
      table = outil(project, "message_board").root_recording
      [
        [ "Bienvenue dans le cursus — tout ce qu'il faut savoir", today - 120,
          "Le cursus démarre le mois prochain. Vous trouverez ici le calendrier des 9 modules, la liste du matériel à prévoir et les consignes d'accès aux 4 Sources. Chaque module est annoncé une semaine avant, avec son programme précis." ],
        [ "Module 4 — strates, successions et lisières", today - 16,
          "Le module 4 porte sur l'étagement de la forêt comestible. Matin : les sept strates, ce qu'elles font et ce qu'elles ne font pas. Après-midi : chantier de plantation d'une lisière sur la parcelle haute. Prévoyez des bottes et de quoi noter sous la pluie." ],
        [ "Module 5 — sur le site-école de Walhain, pas aux 4 Sources", today - 3,
          "Attention au lieu : le module 5 se tient sur le site-école de Walhain. Rendez-vous 9 h 15 sur le parking de l'église. Le covoiturage s'organise dans le salon du projet — merci d'annoncer vos places libres." ]
      ].each do |title, date, body|
        message = poser(project, type: "Message", titre: title, parent: table) do
          Message.new(body: body)
        end
        vieillir(message, date)
      end
      commenter(project, table.children.first, [
        "Est-ce qu'il faut apporter son propre sécateur ?",
        "Oui, et une paire de gants. Le reste du matériel est sur place."
      ])
    end

    def annonces_design(project)
      table = outil(project, "message_board").root_recording
      [
        [ "Compte rendu de la visite du 1er relevé", today - 70,
          "Parcelle de 32 ares, pente régulière de 6 % exposée sud-est. Sol limoneux battant, croûte de battance visible sur le tiers bas après les pluies. Source captée en fond de parcelle, débit faible mais pérenne. Haie relictuelle au nord : aubépine, prunellier, noisetier — à conserver et à compléter." ],
        [ "Plan de masse — version 1 à valider", today - 38,
          "Trois zones : le verger nourricier au centre, la lisière comestible au nord contre la haie existante, et la tonnelle près de la maison. La fauche tardive est conservée sur le tiers haut comme demandé. Les cheminements font 1,80 m pour laisser passer la brouette." ],
        [ "Devis envoyé — validité 60 jours", today - 9,
          "Le devis couvre la fourniture des plants, la préparation du sol à la dent d'ameublement, deux journées de plantation encadrée et le paillage BRF. Il ne couvre pas la clôture anti-chevreuil, chiffrée à part par le porteur." ]
      ].each do |title, date, body|
        message = poser(project, type: "Message", titre: title, parent: table) do
          Message.new(body: body)
        end
        vieillir(message, date)
      end
      commenter(project, table.children.first, [
        "Est-ce qu'on garde les deux merisiers isolés du milieu de parcelle ?",
        "Oui — ils font déjà de l'ombre et serviront de porte-greffe pour les cerisiers doux."
      ])
    end

    def preparation_formation(project)
      todoset = outil(project, "todoset").root_recording
      list = poser(project, type: "Todolist", titre: "Préparation du module 5", parent: todoset) { Todolist.new }
      taches(project, list, [
        [ "Confirmer l'accès au site-école de Walhain", today - 12, true ],
        [ "Imprimer les fiches de strates (16 exemplaires)", today - 5, true ],
        [ "Boucler le covoiturage", today + 2, false ],
        [ "Préparer les échantillons de sol pour l'atelier du matin", today + 4, false ],
        [ "Relire le support « successions » avec Mohammad", today + 9, false ]
      ])

      followed = poser(project, type: "Todolist", titre: "Suivi des participants", parent: todoset) { Todolist.new }
      taches(project, followed, [
        [ "Relancer les deux inscrits sans convention signée", today - 2, false ],
        [ "Envoyer les attestations du module 4", today + 6, false ],
        [ "Caler les entretiens de mi-parcours", today + 20, false ]
      ])
    end

    def preparation_design(project)
      todoset = outil(project, "todoset").root_recording
      list = poser(project, type: "Todolist", titre: "Chantier de plantation", parent: todoset) { Todolist.new }
      taches(project, list, [
        [ "Commander les plants à la pépinière du Bocage", today - 6, true ],
        [ "Réserver la dent d'ameublement", today + 3, false ],
        [ "Organiser la livraison du BRF (24 m³)", today + 10, false ],
        [ "Piqueter les zones sur le terrain", today + 17, false ],
        [ "Briefer les deux bénévoles du chantier", today + 24, false ]
      ])

      studies = poser(project, type: "Todolist", titre: "Études et reprises", parent: todoset) { Todolist.new }
      taches(project, studies, [
        [ "Décaler la tonnelle de 4 m vers l'ouest", today - 4, true ],
        [ "Chiffrer la variante « clôture anti-chevreuil »", today + 1, false ],
        [ "Reprendre le plan après retour du porteur", today + 12, false ]
      ])
    end

    def taches(project, list, rows)
      rows.each_with_index do |(title, due_date, done), i|
        task = poser(project, type: "Todo", titre: title, parent: list) do
          Todo.new(due_on: due_date, completed: done,
                   completed_at: done ? due_date.to_time : nil,
                   completer: done ? user : nil)
        end
        next unless task.persisted?
        # Un seul assigné, et c'est le porteur de la démo. Assigner de VRAIES
        # personnes ferait apparaître du travail fictif dans « Mes tâches » de
        # quelqu'un qui n'a rien demandé — l'issue interdit de toucher aux
        # comptes réels, et ceci en est l'esprit.
        task.recordable.assignee_ids = [ user.id ] if i.even? && task.recordable.assignees.empty?
      end
    end

    def sessions_formation(project)
      schedule = outil(project, "schedule").root_recording
      [
        [ "Module 4 — strates, successions et lisières", today - 14, 9, 17, "Les 4 Sources, Yvoir" ],
        [ "Module 5 — lecture de paysage et relevé", today + 7, 9, 17, "Site-école de Walhain" ],
        [ "Module 6 — palette végétale et associations", today + 35, 9, 17, "Les 4 Sources, Yvoir" ],
        [ "Entretiens individuels de mi-parcours", today + 21, 14, 18, "Visio" ],
        [ "Rendu des travaux de fin de cursus", today + 168, 9, 18, "Les 4 Sources, Yvoir" ]
      ].each { |title, day, start, finish, venue| session(project, schedule, title, day, start, finish, venue) }
    end

    def sessions_design(project)
      schedule = outil(project, "schedule").root_recording
      [
        [ "Relevé de terrain", today - 70, 9, 16, "Sur place" ],
        [ "Présentation du plan de masse au porteur", today - 11, 18, 20, "Sur place" ],
        [ "Journée de plantation — verger nourricier", today + 26, 9, 17, "Sur place" ],
        [ "Journée de plantation — lisière nord", today + 27, 9, 17, "Sur place" ],
        [ "Visite de reprise (printemps)", today + 120, 10, 12, "Sur place" ]
      ].each { |title, day, start, finish, venue| session(project, schedule, title, day, start, finish, venue) }
    end

    def session(project, schedule, title, day, start, finish, venue)
      poser(project, type: "ScheduleEntry", titre: title, parent: schedule) do
        ScheduleEntry.new(starts_at: Time.zone.local(day.year, day.month, day.day, start),
                          ends_at: Time.zone.local(day.year, day.month, day.day, finish),
                          location: venue, all_day: false)
      end
    end

    def documents_formation(project)
      vault = outil(project, "vault").root_recording
      [
        [ "Programme complet du cursus 2026-2027",
          "Les 9 modules, leurs dates, leurs lieux et leurs objectifs pédagogiques. Document remis à l'inscription et mis à jour à chaque changement de lieu." ],
        [ "Fiche — les sept strates de la forêt comestible",
          "Support du module 4. Une strate par page : hauteur, rôle, espèces types en Wallonie, erreurs fréquentes." ],
        [ "Charte du participant",
          "Ce qu'on attend de chacun : présence, participation aux chantiers, respect du matériel et du vivant. Signée à l'entrée en cursus." ],
        [ "Bibliographie et ressources",
          "Les six ouvrages de référence du cursus, plus les articles et vidéos par module. Mise à jour en continu." ]
      ].each { |title, body| document(project, vault, title, body) }
    end

    def documents_design(project)
      vault = outil(project, "vault").root_recording
      [
        [ "Analyse de site — Les Griants",
          "Climat, microclimat, géomorphologie, eau, sol, végétation existante, bâti et accès. Trois sondages à la tarière, pH 6,4, 2,8 % de matière organique, compaction nette à 22 cm." ],
        [ "Palette végétale — version 2",
          "42 espèces réparties sur sept strates, avec pour chacune : quantité, densité cible, fournisseur, conditionnement, période de plantation et soins de la première année." ],
        [ "Cahier des charges de plantation",
          "Préparation du sol, profondeur et diamètre des trous, protections anti-gibier, paillage, arrosage de reprise. Le document que le chantier suit, ligne à ligne." ],
        [ "Compte rendu de l'entrevue du porteur",
          "Attentes, temps disponible, budget, goûts alimentaires, animaux présents et horizon de récolte. La base de tous les arbitrages du design." ]
      ].each { |title, body| document(project, vault, title, body) }
    end

    # ── La palette végétale ────────────────────────────────────────────────────
    #
    # C'est l'outil le plus reconnaissable d'un design Semisto, et celui qu'une
    # démo doit absolument montrer : les strates, les quantités, le chiffrage. Le
    # vocabulaire est celui d'un vrai chantier wallon, pas des noms d'espèces
    # tirés au sort.
    PALETTE = [
      [ "Castanea sativa", "Châtaignier", "canopy", 5, 0.02, 3200, "validated" ],
      [ "Juglans regia", "Noyer commun", "canopy", 3, 0.015, 4100, "validated" ],
      [ "Malus domestica", "Pommier de plein vent", "sub_canopy", 9, 0.04, 2400, "validated" ],
      [ "Prunus avium", "Merisier", "sub_canopy", 4, 0.03, 1900, "proposed" ],
      [ "Corylus avellana", "Noisetier", "shrub", 28, 0.25, 950, "validated" ],
      [ "Ribes nigrum", "Cassissier", "shrub", 45, 0.60, 780, "validated" ],
      [ "Sambucus nigra", "Sureau noir", "shrub", 12, 0.20, 640, "validated" ],
      [ "Symphytum officinale", "Consoude officinale", "herbaceous", 70, 2.0, 320, "validated" ],
      [ "Allium ursinum", "Ail des ours", "ground_cover", 240, 12.0, 90, "proposed" ],
      [ "Fragaria vesca", "Fraisier des bois", "ground_cover", 180, 8.0, 140, "validated" ],
      [ "Actinidia arguta", "Kiwaï", "vine", 5, 0.05, 2600, "proposed" ]
    ].freeze

    def palette_design(project)
      root = outil(project, "palette").root_recording
      PALETTE.each do |latin, shared, layer, quantity, density, price, status|
        poser(project, type: "PaletteItem", titre: shared, parent: root) do
          PaletteItem.new(name: latin, common_name: shared, strata: layer,
                          quantity: quantity, target_density: density,
                          unit_price_cents: price, status: status,
                          supplier: "Pépinière du Bocage",
                          planting_period: "Novembre à mars")
        end
      end
    end

    def document(project, vault, title, body)
      poser(project, type: "Document", titre: title, parent: vault) { Document.new(body: body) }
    end

    # ── Les inscrits ───────────────────────────────────────────────────────────
    #
    # Des CONTACTS de démonstration, jamais des comptes utilisateurs (l'issue met
    # la création de comptes hors périmètre). Leurs adresses sont en `.invalid` —
    # un TLD réservé par la RFC 2606, qui ne résout nulle part : même si un envoi
    # partait un jour d'ailleurs, il ne pourrait atteindre personne.
    INSCRITS = [
      [ "Camille", "Deville", "confirmed" ],
      [ "Nadia", "Ben Ali", "confirmed" ],
      [ "Thibaut", "Lambrechts", "confirmed" ],
      [ "Élise", "Vanhove", "confirmed" ],
      [ "Marc", "Dessy", "registered" ],
      [ "Fatou", "Diallo", "registered" ],
      [ "Pierre-Yves", "Grégoire", "registered" ],
      [ "Anne", "Steenberghe", "waitlist" ],
      [ "Joris", "Vandenbroucke", "cancelled" ]
    ].freeze

    def inscrits_formation(project)
      list = outil(project, "participant_list").root_recording

      category = poser(project, type: "ParticipantCategory", titre: "Tarif plein", parent: list) do
        ParticipantCategory.new(label: "Tarif plein", price_cents: 145_000, deposit_cents: 30_000, quota: 16)
      end

      INSCRITS.each do |first_name, name, status|
        contact = contact_demo(first_name, name)
        already = project.recordings.where(recordable_type: "Participant").preload(:recordable)
                     .any? { |r| r.recordable&.contact_id == contact.id }
        next if already

        Recording.compose!(bucket: project, creator: user, parent: list,
                           title: "#{first_name} #{name}",
                           recordable: Participant.new(contact: contact, status: status,
                                                       participant_category: category.recordable,
                                                       source: "manual",
                                                       terms_accepted_at: status == "cancelled" ? nil : (today - 100).to_time))
      end
    end

    def contact_demo(first_name, name)
      email = "#{first_name.parameterize}.#{name.parameterize}@demo.invalid"
      hub.contacts.demos.find_by(email: email) ||
        hub.contacts.create!(demo: true, kind: "person", first_name: first_name, last_name: name,
                             email: email, region: "Wallonie")
    end

    # ── Les heures pointées ────────────────────────────────────────────────────
    #
    # `billable: false` partout : ce sont des heures de démonstration, les
    # présenter comme facturables serait la porte ouverte à ce qu'elles finissent
    # dans une facture. Elles ne portent aucun taux, donc aucune valorisation.
    def heures(project, rows)
      rows.each do |number, day, what, phase|
        poser(project, type: "Timesheet", titre: what) do
          Timesheet.new(user: user, hours: number, worked_on: day, description: what,
                        phase: phase, billable: false, kilometers: 0)
        end
      end
    end

    def salon(project, rows)
      room = outil(project, "campfire").root_recording.recordable
      rows.each_with_index do |text, i|
        next if room.lines.exists?(body: text)
        row = room.lines.create!(creator: user, body: text)
        row.update_columns(created_at: (rows.size - i).days.ago, updated_at: (rows.size - i).days.ago)
      end
    end

    def commenter(project, target, texts)
      return if target.nil?
      texts.each do |text|
        next if target.children.where(recordable_type: "Comment").preload(:recordable)
                     .any? { |r| r.recordable&.body.to_s.include?(text.first(30)) }
        Recording.compose!(bucket: project, creator: user, parent: target, title: nil,
                           recordable: Comment.new(body: text))
      end
    end

    # Un contenu daté d'aujourd'hui alors qu'il parle d'il y a trois mois se
    # remarque tout de suite. `update_columns` court-circuite les callbacks
    # exprès : rien ne doit se redéclencher en reculant une date.
    def vieillir(recording, date)
      return if recording.nil? || recording.created_at.to_date == date
      moment = date.to_time.change(hour: 9)
      recording.update_columns(created_at: moment, updated_at: moment)
      recording.recordable&.update_columns(created_at: moment, updated_at: moment)
    end
  end
end
