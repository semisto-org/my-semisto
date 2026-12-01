module Legacy
  # G7 — import du calendrier Notion « Calendrier Semisto » (526 événements) vers
  # les `ScheduleEntry` (recordables) de Terranova. Un événement Notion = une entrée
  # de calendrier rattachée au `Schedule` d'un projet du hub Semisto.
  #
  # Source rejouable : le dump figé `Reference/notion-calendar-dump.json` (extrait via
  # MCP Notion, committé). L'importeur lit CE fichier — jamais Notion directement.
  #
  # Idempotence (héritée de Legacy::Importer) : clé LegacyRef = URL de la page Notion,
  # namespace `notion_calendar`. Rejouer = zéro doublon (find-by-LegacyRef d'abord ;
  # enrich ne remplit que les champs vides — la prod vivante fait foi).
  #
  # Routage du projet cible (ordre strict, décision Michael 2026-07-11) :
  #   1. relation Design  → projet `kind: design`  de nom correspondant (s'il existe) ;
  #   2. relation Formation → projet `kind: academy` de nom correspondant ;
  #   3. relation Projet  → projet (tout kind) de nom correspondant ;
  #   4. relation Pôle seule → UN projet PAR PÔLE (kind: circle ; créé s'il manque) ;
  #   5. sinon, heuristique par mots-clés du Libellé → un pôle ;
  #   6. rien → projet dédié « Calendrier Semisto » (créé au hub Semisto).
  # Les cas 1-3 ne CRÉENT jamais de projet : si aucun projet Terranova ne correspond
  # au nom de la relation, on retombe sur le signal suivant (pôle / heuristique /
  # fallback). Seuls les cas 4-6 matérialisent un projet (circle) idempotent.
  class NotionCalendarImporter < Legacy::Importer
    LEGACY_TABLE = "notion_calendar".freeze

    # Nom de pôle Notion → Pole Terranova (canonical_key) quand il en existe un
    # équivalent (association `project.pole`, pur confort ; nil = pas de lien).
    POLE_CANONICAL = {
      "Design Labs"     => "design_lab",
      "Academy"         => "academy",
      "Pépinière-école" => "nursery"
    }.freeze

    def initialize(hub:, creator:)
      @hub = hub
      @creator = creator
      @created_pole_projects = []
      @routing = Hash.new(0)          # étiquette de routage → compte
      @pole_project_cache = {}
      @named_project_cache = {}
      @participants_attached = 0
      @pages_created = 0
      super()
    end

    attr_reader :created_pole_projects, :routing, :participants_attached, :pages_created

    def legacy_table = LEGACY_TABLE
    def target_class = ScheduleEntry

    # `events` = tableau d'objets du dump (clés symboles). La clé d'idempotence
    # (`:id` attendu par la base) = l'URL Notion.
    def run(events)
      rows = Array(events).map do |e|
        e = e.symbolize_keys
        e.merge(id: e[:notion_url])
      end
      super(rows)
    end

    # Rapport enrichi (routage + projets de pôle créés + participants).
    def summary
      report.to_h.merge(
        routing: routing,
        created_pole_projects: created_pole_projects,
        participants_attached: participants_attached,
        pages_created: pages_created
      )
    end

    private

    attr_reader :hub, :creator

    # Enrichissables au rejeu (la prod fait foi ; seuls les champs VIDES sont remplis).
    # NB : ni `all_day` (un booléen `false` est « blank » → serait réécrit à chaque
    # rejeu), ni `notes` (posés une fois à la création dans build_record).
    def attributes(row)
      starts_at, ends_at = parse_datetimes(row)
      { starts_at: starts_at, ends_at: ends_at, location: row[:lieu].presence }.compact
    end

    def build_record(_attrs, row)
      project, label = route_project(row)
      return nil unless project

      @routing[label] += 1
      schedule = schedule_root(project)
      starts_at, ends_at = parse_datetimes(row)

      Recording.compose!(
        bucket: project, creator: creator, parent: schedule,
        recordable: ScheduleEntry.new(
          starts_at: starts_at, ends_at: ends_at,
          all_day: all_day?(row), location: row[:lieu].presence,
          notes: build_notes(row)
        ),
        title: row[:libelle].presence || "Événement"
      ).recordable
    end

    # Additif et idempotent : rattache les participants résolus (membres du hub)
    # ET matérialise la PAGE riche de l'événement (G9) = un Document enfant.
    def after_import_row(record, row, _ref)
      attach_participants(record, row)
      ensure_page(record, row)
    end

    # ── Page riche liée (G9) ───────────────────────────────────────────────────
    # Le corps de page Notion devient un `Document` recordable, ENFANT de la
    # Recording de l'événement (parent_id) — commentaires/versions/pièces jointes
    # /recherche/API hérités du socle. Idempotent : ne crée le Document qu'une fois
    # (guard `entry.page` avant `compose!`), donc un rejeu ne duplique aucune page
    # (même discipline que `notes`, posé une seule fois à la création).
    #
    # Les liens/refs de pièces jointes présents dans le markdown restent CLIQUABLES
    # dans le corps (via `inline`). Le TÉLÉCHARGEMENT réel des fichiers Notion
    # (ActiveStorage) est hors périmètre G9 tant que le dump ne porte pas d'URL de
    # fichier téléchargeable — la référence texte/lien est conservée (chantier séparé).
    def ensure_page(entry, row)
      body_md = row[:page_body_markdown]
      return if body_md.blank?
      return if entry.page # déjà créée — rejeu idempotent, zéro doublon

      html = markdown_to_html(body_md)
      return if html.blank?

      entry_recording = entry.recording
      Recording.compose!(
        bucket: entry_recording.bucket, creator: creator, parent: entry_recording,
        recordable: Document.new, title: page_title(entry_recording.title)
      ).recordable.update!(body: html)
      @pages_created += 1
    end

    def page_title(event_title)
      "Compte-rendu — #{event_title}"
    end

    # ── Routage ──────────────────────────────────────────────────────────────
    def route_project(row)
      rel = row[:relations] || {}

      if (p = match_named_project([ "design" ], relation_name(rel, :design)))
        return [ p, "design_relation" ]
      end
      if (p = match_named_project([ "academy" ], relation_name(rel, :formation)))
        return [ p, "formation_relation" ]
      end
      if (p = match_named_project(Project::KINDS, relation_name(rel, :projet)))
        return [ p, "projet_relation" ]
      end
      if (pole = relation_name(rel, :pole))
        return [ ensure_pole_project(pole), "pole_project" ]
      end
      if (pole = infer_pole_from_title(row[:libelle]))
        return [ ensure_pole_project(pole), "name_heuristic" ]
      end
      [ ensure_fallback_project, "fallback_calendrier" ]
    end

    # Premier nom résolu (non-nil) d'une relation (tableau de {id, name}).
    def relation_name(rel, key)
      Array(rel[key]).filter_map { |r| r.symbolize_keys[:name].presence }.first
    end

    # Projet Terranova existant dont le nom (normalisé) correspond, parmi `kinds`.
    # Ne crée jamais. Cache par kind pour éviter N requêtes.
    def match_named_project(kinds, name)
      return nil if name.blank?
      target = normalize(name)
      kinds.each do |kind|
        pool = (@named_project_cache[kind] ||= hub.projects.where(kind: kind).to_a)
        found = pool.find { |p| normalize(p.name) == target }
        return found if found
      end
      nil
    end

    # UN projet (circle) par pôle, créé s'il manque. Idempotent (find_by nom+kind).
    def ensure_pole_project(pole_name)
      @pole_project_cache[pole_name] ||= begin
        project = hub.projects.find_by(kind: "circle", name: pole_name)
        unless project
          project = hub.projects.create!(kind: "circle", name: pole_name, creator: creator)
          if (key = POLE_CANONICAL[pole_name]) && (pole = hub.poles.find_by(canonical_key: key))
            project.update!(pole: pole)
          end
          @created_pole_projects << pole_name
        end
        ensure_schedule(project)
        project
      end
    end

    FALLBACK_NAME = "Calendrier Semisto".freeze

    def ensure_fallback_project
      @fallback_project ||= begin
        project = hub.projects.find_by(kind: "circle", name: FALLBACK_NAME) ||
                  hub.projects.create!(kind: "circle", name: FALLBACK_NAME, creator: creator).tap do
                    @created_pole_projects << FALLBACK_NAME
                  end
        ensure_schedule(project)
        project
      end
    end

    # Recording racine du Schedule du projet (installé si absent). Idempotent.
    def schedule_root(project)
      ensure_schedule(project).root_recording
    end

    def ensure_schedule(project)
      project.tools.find_by(kind: "schedule") ||
        project.install_tool!(kind: "schedule", creator: creator)
    end

    # ── Heuristique de pôle par mots-clés du Libellé (cas 5) ─────────────────
    # Best-effort documenté : ne sert que quand aucune relation n'est résolue.
    def infer_pole_from_title(title)
      return nil if title.blank?
      t = normalize(title)
      case t
      when /\bca semisto\b/, /\bag\b/, /assemblee generale/, /conseil d.?administration/, /\bca\b.*semisto/
        "Admin & Finances"
      when /reunion de pole\s+(design|academy|pepiniere|communication|kids)/
        { "design" => "Design Labs", "academy" => "Academy", "pepiniere" => "Pépinière-école",
          "communication" => "Communication", "kids" => "Kids" }[$1]
      when /jardins? d.?ici/, /peer review/, /design day/, /bureau d.?etudes/, /\bdesign\b/
        "Design Labs"
      when /pepiniere/, /camp de base/, /\bstage\b/, /\bcev\b/, /plantation/
        "Pépinière-école"
      when /\bjf ?pro\b/, /jfpro/, /\bcfc\b/, /\bcursus\b/, /formation/, /conference/, /\bfocus\b/
        "Academy"
      when /communication/, /newsletter/, /\bsite web\b/, /leaflet/, /\blogo\b/
        "Communication"
      when /food forest hero/, /\bffh\b/
        "Food Forest Heroes"
      when /\bkids\b/, /minecraft/
        "Kids"
      end
    end

    # ── Dates / heures ───────────────────────────────────────────────────────
    def parse_datetimes(row)
      start_raw = row[:start].to_s
      return [ nil, nil ] if start_raw.blank?

      base = safe_date(start_raw)
      return [ nil, nil ] unless base
      datetime = row[:is_datetime].to_i == 1

      start_hm, end_hm = parse_heure(row[:heure])

      # Toujours construire les heures dans Time.zone (Europe/Brussels) : sur le
      # conteneur prod, Time système = UTC, donc `Date#to_time` décalait les
      # heures de +2 h. `Date#in_time_zone` ancre minuit dans la zone appli.
      starts_at =
        if datetime
          safe_time(start_raw) || base.in_time_zone
        elsif start_hm
          base.in_time_zone.change(hour: start_hm[0], min: start_hm[1])
        else
          base.in_time_zone
        end

      end_base = row[:end].present? ? safe_date(row[:end]) : nil
      ends_at =
        if end_base && end_hm
          end_base.in_time_zone.change(hour: end_hm[0], min: end_hm[1])
        elsif end_base
          end_base.in_time_zone.change(hour: 23, min: 59)   # multi-jours : dernier jour inclus
        elsif end_hm && !datetime
          base.in_time_zone.change(hour: end_hm[0], min: end_hm[1]) # plage même jour « 9h à 17h »
        end

      [ starts_at, ends_at ]
    end

    def all_day?(row)
      return false if row[:is_datetime].to_i == 1
      parse_heure(row[:heure]).first.nil?  # une heure de début parsée ⇒ événement horodaté
    end

    # Parseur best-effort « 9h », « 9h30 à 17h », « 9h30-11h30 », « 09:00-17:00 »…
    # Retourne [[h,m] début, [h,m] fin] (l'un ou l'autre peut être nil).
    def parse_heure(str)
      return [ nil, nil ] if str.blank?
      times = str.to_s.scan(/(\d{1,2})\s*[h:]\s*(\d{2})?/).filter_map do |h, m|
        h = h.to_i
        m = m.to_i
        next if h > 23 || m > 59
        next if h < 5 # écarte les durées (« 2h ») et bruit — heure de journée improbable
        [ h, m ]
      end
      [ times[0], times[1] ]
    end

    def heure_parsed?(row)
      !parse_heure(row[:heure]).first.nil?
    end

    def safe_date(str)
      Date.parse(str.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def safe_time(str)
      Time.zone.parse(str.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    # ── Notes (rich text ActionText) — le PETIT champ événement (G9) ───────────
    # Depuis G9, les `notes` de l'événement ne portent QUE la propriété courte
    # Notion (`notes_property`) + une ligne méta « Type : … » et, si l'heure n'a pu
    # être posée sur la date, « Horaire : … ». Le CORPS de page Notion part dans un
    # `Document` enfant (voir `ensure_page`), pas dans les notes. Ce mapping colle au
    # modèle Notion : petit champ → notes, page riche → Document.
    def build_notes(row)
      parts = []

      types = Array(row[:types]).map(&:to_s).reject(&:blank?)
      parts << "<p><strong>Type :</strong> #{h(types.join(', '))}</p>" if types.any?

      if row[:heure].present? && !heure_parsed?(row)
        parts << "<p><strong>Horaire :</strong> #{h(row[:heure])}</p>"
      end

      if row[:notes_property].present?
        parts << paragraphs(row[:notes_property])
      end

      parts.reject(&:blank?).join("\n")
    end

    # Convertisseur markdown → HTML léger (pas de dépendance gem). Couvre les blocs
    # produits par la spec d'extraction : titres, listes, cases à cocher, liens,
    # gras/italique, paragraphes. ActionText assainit le HTML en sortie.
    def markdown_to_html(md)
      lines = md.to_s.gsub("\r\n", "\n").split("\n")
      out = []
      in_list = false
      close_list = -> { (out << "</ul>"; in_list = false) if in_list }

      lines.each do |raw|
        line = raw.rstrip
        if line.strip.empty?
          close_list.call
          next
        end

        if (m = line.match(/^\s*[-*]\s+\[( |x|X)\]\s+(.*)$/))
          out << "<ul>" unless in_list
          in_list = true
          mark = m[1].downcase == "x" ? "☑" : "☐"
          out << "<li>#{mark} #{inline(m[2])}</li>"
        elsif (m = line.match(/^\s*[-*]\s+(.*)$/))
          out << "<ul>" unless in_list
          in_list = true
          out << "<li>#{inline(m[1])}</li>"
        elsif (m = line.match(/^(\#{1,6})\s+(.*)$/))
          close_list.call
          level = [ m[1].length + 1, 6 ].min # jamais de <h1>
          out << "<h#{level}>#{inline(m[2])}</h#{level}>"
        else
          close_list.call
          out << "<p>#{inline(line.strip)}</p>"
        end
      end
      close_list.call
      out.join("\n")
    end

    # Inline : échappe le HTML, puis restitue liens / gras / italique.
    def inline(text)
      s = h(text)
      s = s.gsub(/\[([^\]]+)\]\(([^)\s]+)\)/) { "<a href=\"#{$2}\">#{$1}</a>" }
      s = s.gsub(/\*\*([^*]+)\*\*/) { "<strong>#{$1}</strong>" }
      s = s.gsub(/(?<!\w)_([^_]+)_(?!\w)/) { "<em>#{$1}</em>" }
      s
    end

    # Texte brut multi-lignes (propriété Notes) → paragraphes échappés.
    def paragraphs(text)
      text.to_s.gsub("\r\n", "\n").split(/\n{2,}/).map do |block|
        "<p>#{block.split("\n").map { |l| h(l) }.join('<br>')}</p>"
      end.join("\n")
    end

    def h(text) = ERB::Util.html_escape(text.to_s)

    # ── Participants ─────────────────────────────────────────────────────────
    def attach_participants(record, row)
      emails = Array(row[:participant_emails]).map { |e| e.to_s.strip.downcase }.reject(&:blank?).uniq
      return if emails.empty?

      users = User.where(email_address: emails).to_a
      return if users.empty?
      member_ids = hub.memberships.where(user_id: users.map(&:id)).pluck(:user_id).to_set

      users.each do |user|
        next unless member_ids.include?(user.id) # jamais de fuite inter-hub
        rec = record.schedule_entry_participants.find_or_create_by!(user: user)
        @participants_attached += 1 if rec.previously_new_record?
      end
    end

    # ── Normalisation de nom (match projets / pôles) ─────────────────────────
    def normalize(str)
      str.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "")
         .downcase.gsub(/[^a-z0-9]+/, " ").strip
    end
  end
end
