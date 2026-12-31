require "zip"

# #1426 — L'HISTORIQUE SLACK DANS LES SALONS CHAT.
#
# Michael, le 2026-10-05 : quitter Slack est l'un des plus gros chantiers des
# semaines à venir. La Messagerie (#1425) donne la vue ; cet importeur y verse
# l'historique, à partir de deux fichiers et de rien d'autre :
#
#   • l'EXPORT Slack (le ZIP que donne « Paramètres → Importer/Exporter ») :
#     `users.json`, `channels.json` (+ `groups.json` pour les privés), puis un
#     dossier par canal, un fichier JSON par jour ;
#   • la TABLE DE CORRESPONDANCE validée par Michael (`correspondance.json`,
#     tirée de l'artifact « Correspondance Slack → Terranova ») : chaque canal
#     vers un projet ou « ignorer », chaque personne vers un e-mail ou « ignorer ».
#
# Les règles, toutes décidées dans le fil du 2026-10-05 :
#
#   1. UN SALON PAR CANAL. Plusieurs canaux vers un même projet (#general,
#      #life… vers le QG) donnent chacun leur outil Chat, nommé d'après le
#      canal. Un canal seul vers un projet qui n'a qu'un Chat s'y verse.
#   2. L'ACCÈS EST CELUI DU PROJET, pas celui du canal : chaque salon importé
#      abonne TOUS les membres du projet — y compris au-delà du premier salon,
#      que `install_tool!` n'abonne pas d'office (#825).
#   3. PAS DE FILS. Une réponse de fil devient une ligne du salon, à sa date.
#   4. RIEN N'EST INVENTÉ. Un projet ou un e-mail introuvable ARRÊTE l'import
#      en le nommant (`#problemes`) ; on ne crée ni projet ni compte.
#   5. PERSONNE N'EST DÉRANGÉ. Les lignes sont écrites en masse (`insert_all`),
#      donc sans diffusion, sans notification, sans réveil de Nova : dix ans de
#      Slack ne doivent pas sonner chez tout le monde. Et chacun a l'historique
#      pour LU à la fin, sinon la Messagerie afficherait des milliers de non-lus.
#   6. LES ANCIENS MEMBRES GARDENT LEURS MESSAGES. Une personne « ancien »
#      dans la table est retrouvée par son e-mail dans TOUT Terranova, ou créée
#      sans accès à aucun hub ni aucun e-mail envoyé : ses messages s'affichent
#      sous son nom comme les autres, mais elle n'entre nulle part. C'est
#      l'équivalent d'un compte Slack désactivé (choix de Michael, 2026-10-05).
#   7. REJOUABLE. Chaque ligne porte `import_ref` (« slack:<canal>:<ts> ») sous
#      un index unique : un second passage n'ajoute que ce qui manque.
class Legacy::SlackImporter
  # Les sous-types qui ne sont pas des messages de quelqu'un : arrivées,
  # départs, changements de sujet… Les garder ferait du bruit, pas de l'histoire.
  GUARDED_SUBTYPES = [ nil, "thread_broadcast", "me_message", "file_share" ].freeze

  Channel = Data.define(:slack_id, :nom, :project_name)

  attr_reader :hub, :report

  def initialize(hub:, export:, correspondance:, now: Time.current)
    @hub = hub
    @export = export.to_s
    @mapping = correspondance.is_a?(Hash) ? correspondance : JSON.parse(File.read(correspondance))
    @now = now
    @report = []
  end

  # Tout ce qui empêcherait l'import de faire ce que la table promet. Vide = feu
  # vert. Lu AVANT toute écriture : un import à moitié fait vaut moins que rien.
  def problems
    @problems ||= begin
      liste = []
      canaux.each do |c|
        unless project_for(c)
          proches = similar_projects(c.project_name)
          liste << "Projet introuvable dans le hub #{hub.name} : « #{c.project_name} » (canal ##{c.nom})" +
                   (proches.any? ? " — proches : #{proches.map { |n| "« #{n} »" }.join(", ")}" : "")
        end
        liste << "Canal absent de l'export : ##{c.nom}" unless slack_files.any? { |f| f.start_with?("#{c.nom}/") }
      end
      associated_people.each do |p|
        liste << "Compte Terranova introuvable : #{p["email_terranova"]} (#{p["nom"]})" unless user_for_email(p["email_terranova"])
      end
      former.each do |p|
        liste << "Ancien membre sans e-mail : #{p["nom"] || p["slack_id"]}" if address_of(p).empty?
      end
      liste
    end
  end

  # À blanc par défaut : on compte, on ne touche à rien.
  def import!(dry_run: true)
    raise ArgumentError, "Import impossible :\n  - #{problems.join("\n  - ")}" if problems.any?

    @created_accounts = dry_run ? former_to_create.map { |p| address_of(p) } : create_former!
    @report = canaux.map { |canal| import_channel(canal, dry_run:) }
  end

  # Les adresses des anciens membres qui n'avaient pas encore de compte.
  def created_accounts = @created_accounts || []

  # LES FICHIERS JOINTS, RAPATRIÉS APRÈS COUP.
  #
  # L'export Slack ne contient pas les fichiers : chaque message n'en porte que
  # l'adresse (`url_private_download`), signée par un jeton d'export (`?t=xoxe-…`)
  # que Slack ajoute tant que les liens d'export ne sont pas révoqués. Le premier
  # import (2026-10-05) n'en gardait que le nom (« 📎 Barsy(1).jpg ») ; ce passage
  # télécharge chaque fichier et le JOINT à la ligne déjà importée, retrouvée par
  # son `import_ref` — le message garde sa date, son auteur, et personne n'est
  # prévenu (aucune diffusion, aucun horodatage touché).
  #
  # Une ligne de chat porte UN fichier : le premier va sur la ligne du message,
  # les suivants sur des lignes sœurs (« slack:<canal>:<ts>:<n> »), à la même
  # date. Le « 📎 nom » d'un fichier rapatrié quitte le texte ; celui d'un
  # fichier perdu y reste, pour qu'on sache qu'il y en avait un.
  #
  # Rejouable : une ligne qui a déjà son fichier n'est plus touchée. À blanc,
  # on compte, et on télécharge UN fichier pour dire si les liens marchent.
  # `download_audio` rend [io, content_type] ou lève ; injectable pour les tests.
  def repatriate_files!(dry_run: true, telecharger: method(:download_from_slack))
    raise ArgumentError, "Rapatriement impossible :\n  - #{problems.join("\n  - ")}" if problems.any?

    summary = { fichiers: 0, deja_la: 0, rapatries: 0, sans_ligne: 0, indisponibles: 0, echecs: [], essai: nil }
    canaux.each do |canal|
      channel_messages(canal).each do |message|
        Array(message["files"]).each_with_index do |fichier, rang|
          summary[:fichiers] += 1
          ref = "slack:#{canal.slack_id}:#{message["ts"]}"
          ligne = CampfireLine.find_by(import_ref: ref)
          next summary[:sans_ligne] += 1 unless ligne

          cible = rang.zero? ? ligne : CampfireLine.find_by(import_ref: "#{ref}:#{rang}")
          next summary[:deja_la] += 1 if cible&.attachment&.attached?

          url = file_address(fichier)
          next summary[:indisponibles] += 1 unless url

          if dry_run
            summary[:essai] ||= attempt(fichier, url, telecharger)
            next
          end

          begin
            io, type = telecharger.call(url)
            attach!(ligne, cible, rang, ref, fichier, io, type)
            summary[:rapatries] += 1
          rescue => e
            summary[:echecs] << "##{canal.nom} · #{file_name(fichier)} : #{e.message}"
          end
        end
      end
    end
    summary
  end

  private

  # Un fichier supprimé, masqué par la limite du plan gratuit (`hidden_by_limit`)
  # ou hébergé ailleurs (Google Drive…) n'a rien à télécharger chez Slack.
  def file_address(fichier)
    return nil if %w[tombstone hidden_by_limit external].include?(fichier["mode"])

    fichier["url_private_download"].presence || fichier["url_private"].presence
  end

  def file_name(fichier) = fichier["name"].presence || fichier["title"].presence || fichier["id"].to_s

  def attempt(fichier, url, telecharger)
    telecharger.call(url)
    "OK (#{file_name(fichier)})"
  rescue => e
    "ÉCHEC (#{file_name(fichier)}) : #{e.message}"
  end

  def attach!(ligne, cible, rang, ref, fichier, io, type)
    nom = file_name(fichier)
    CampfireLine.transaction do
      unless cible
        # Une microseconde par rang : les fichiers d'un même message gardent leur ordre.
        a = ligne.created_at + Rational(rang, 1_000_000)
        id = CampfireLine.insert_all([ { campfire_id: ligne.campfire_id, creator_id: ligne.creator_id,
                                         created_at: a, updated_at: a, import_ref: "#{ref}:#{rang}" } ],
                                     returning: %w[id]).first["id"]
        cible = CampfireLine.find(id)
      end
      blob = ActiveStorage::Blob.create_and_upload!(io:, filename: nom,
                                                    content_type: fichier["mimetype"].presence || type)
      # Sans `no_touching`, joindre toucherait la ligne : `updated_at` bougerait
      # et sa diffusion partirait vers tous les abonnés du salon.
      CampfireLine.no_touching { ActiveStorage::Attachment.create!(name: "attachment", record: cible, blob:) }

      lignes = ligne.reload.body.to_s.split("\n")
      if (i = lignes.index("📎 #{nom}"))
        lignes.delete_at(i)
        ligne.update_column(:body, lignes.join("\n").presence)
      end
    end
  end

  # Le lien d'export porte son jeton (`?t=…`). À défaut (lien révoqué, export
  # ancien), un jeton d'application Slack (`SLACK_TOKEN`, portée `files:read`)
  # ouvre les mêmes adresses. Slack répond une page de connexion HTML, en 200,
  # quand le jeton ne vaut rien : elle est refusée, pas jointe à sa place.
  def download_from_slack(url, redirects: 5)
    uri = URI(url)
    requete = Net::HTTP::Get.new(uri)
    requete["Authorization"] = "Bearer #{ENV["SLACK_TOKEN"]}" if ENV["SLACK_TOKEN"].present? && uri.host.to_s.end_with?("slack.com")
    reponse = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 120) do |http|
      http.request(requete)
    end
    case reponse
    when Net::HTTPRedirection
      raise "trop de redirections" if redirects.zero?

      download_from_slack(URI.join(url, reponse["location"]).to_s, redirects: redirects - 1)
    when Net::HTTPSuccess
      type = reponse.content_type.to_s
      raise "Slack a répondu une page HTML (lien révoqué ou jeton refusé)" if type == "text/html"

      [ StringIO.new(reponse.body), type ]
    else
      raise "HTTP #{reponse.code}"
    end
  end


  def canaux
    @channels ||= Array(@mapping["canaux"]).select { |c| c["decision"] == "existant" }
                                               .map { |c| Channel.new(slack_id: c["slack_id"], nom: c["nom"], project_name: c["projet"].to_s.strip) }
  end

  def associated_people = Array(@mapping["personnes"]).select { |p| p["decision"] == "associer" }
  def former = Array(@mapping["personnes"]).select { |p| p["decision"] == "ancien" }

  # L'adresse d'un ancien : celle que la table donne, sinon celle de Slack.
  def address_of(personne)
    (personne["email_terranova"].presence || slack_users[personne["slack_id"]]&.dig("profile", "email")).to_s.strip.downcase
  end

  def former_existing(personne)
    adresse = address_of(personne)
    return nil if adresse.empty?

    User.find_by("lower(email_address) = ?", adresse) ||
      User.joins(:email_aliases).find_by("lower(user_email_aliases.email_address) = ?", adresse)
  end

  def former_to_create = former.reject { |p| former_existing(p) }

  # Un compte nu : aucune adhésion à un hub (donc aucun accès), un mot de passe
  # que personne ne connaît, et aucun e-mail — la création d'un User n'en
  # envoie pas, seule une invitation le ferait.
  def create_former!
    former_to_create.map do |p|
      slack = slack_users[p["slack_id"]] || {}
      nom = p["nom"].presence || slack.dig("profile", "real_name").presence || slack["real_name"].presence || slack["name"]
      User.create!(email_address: address_of(p), full_name: nom, password: SecureRandom.hex(24)).email_address
    end.tap { @authors = nil }
  end

  # slack_id → User, pour les personnes associées et les anciens (`:a_creer`
  # tant qu'un passage à blanc n'a pas créé leur compte). Une personne
  # « ignorer », un bot ou un compte absent de la table n'a PAS d'auteur : ses
  # messages sont comptés comme écartés, jamais attribués à quelqu'un d'autre.
  def authors
    @authors ||= associated_people.to_h { |p| [ p["slack_id"], user_for_email(p["email_terranova"]) ] }
                                    .merge(former.to_h { |p| [ p["slack_id"], former_existing(p) || :a_creer ] }).compact
  end

  # L'adresse du compte, OU une adresse qu'il a absorbée lors d'une fusion
  # (#549) — c'est ce qui fait que « julie@ » retrouve « j.durieux@ ».
  def user_for_email(email)
    adresse = email.to_s.strip.downcase
    return nil if adresse.empty?

    hub.users.find_by("lower(users.email_address) = ?", adresse) ||
      hub.users.joins(:email_aliases).find_by("lower(user_email_aliases.email_address) = ?", adresse)
  end

  # Le projet que la table nomme, retrouvé sans tenir compte de la casse, des
  # accents ni de la ponctuation : la table a été saisie à la main, et
  # « Jardins d Ici » doit trouver « Jardins d'Ici ». « QG » sans projet de ce nom est le QG du
  # hub, quel que soit son nom (il naît « HQ », `Hub#ensure_hq!`).
  def project_for(canal)
    cle = name_key(canal.project_name)
    @projects_by_key ||= hub.projects.order(:id).group_by { |p| name_key(p.name) }
    @projects_by_key[cle]&.first || (hub.hq_project if %w[qg hq].include?(cle))
  end

  # Les projets dont le nom partage un mot (4 lettres et plus) avec celui de la
  # table : de quoi corriger la table sans aller fouiller la base.
  def similar_projects(nom)
    mots = I18n.transliterate(nom.to_s).downcase.scan(/[a-z0-9]{4,}/)
    return [] if mots.empty?

    hub.projects.order(:name).pluck(:name).select { |n| mots.any? { |m| name_key(n).include?(m) } }.first(5)
  end

  def name_key(nom) = I18n.transliterate(nom.to_s).downcase.gsub(/[^a-z0-9]/, "")

  def import_channel(canal, dry_run:)
    projet = project_for(canal)
    messages = channel_messages(canal)
    gardes, ecartes = messages.partition { |m| GUARDED_SUBTYPES.include?(m["subtype"]) && authors.key?(m["user"]) }
    salon, origin = dry_run ? planned_channel(canal, projet) : channel_for(canal, projet)

    imported = 0
    unless dry_run
      lignes = gardes.filter_map { |m| slack_line(salon.recordable, canal, m) }
      lignes.each_slice(1000) do |lot|
        imported += CampfireLine.insert_all(lot, unique_by: :index_campfire_lines_on_import_ref, returning: %w[id]).length
      end
      subscribe_and_mark_read(salon, projet)
    end

    { canal: "##{canal.nom}", projet: projet.name, salon: origin,
      messages: messages.size, a_importer: gardes.size, imported:, ecartes: ecartes.size }
  end

  # Le salon où verser le canal, sans rien écrire (pour le passage à blanc).
  def planned_channel(canal, projet)
    existant = existing_channel(canal, projet)
    existant ? [ existant, "existant" ] : [ nil, "à créer : #{canal.nom}" ]
  end

  def channel_for(canal, projet)
    existant = existing_channel(canal, projet)
    return [ existant, "existant" ] if existant

    tool = projet.install_tool!(kind: "campfire", name: canal.nom, creator: creator_for(projet))
    [ tool.root_recording, "créé : #{canal.nom}" ]
  end

  # Un canal seul vers son projet se verse dans l'unique Chat qui y est déjà.
  # Sinon (plusieurs canaux, ou plusieurs Chats) : le salon qui porte le nom du
  # canal — celui qu'un premier passage a créé, ce qui rend l'import rejouable.
  def existing_channel(canal, projet)
    chats = projet.tools.where(kind: "campfire").includes(:root_recording).to_a
    seul_canal = canaux.count { |c| project_for(c)&.id == projet.id } == 1
    return chats.first.root_recording if seul_canal && chats.one?

    chats.find { |t| (t.name.presence || t.root_recording&.title).to_s.casecmp?(canal.nom) }&.root_recording
  end

  def creator_for(projet)
    projet.creator || hub.memberships.find_by(role: "admin")&.user
  end

  def subscribe_and_mark_read(salon, projet)
    projet.members.reject(&:ai?).each do |membre|
      salon.subscribe!(membre)
      CampfireRead.touch_read(user: membre, campfire: salon.recordable, at: @now)
    end
  end

  def slack_line(campfire, canal, message)
    corps = plain_text_of(message)
    return nil if corps.blank?

    a = Time.zone.at(message["ts"].to_f)
    { campfire_id: campfire.id, creator_id: authors.fetch(message["user"]).id, body: corps,
      created_at: a, updated_at: a, import_ref: "slack:#{canal.slack_id}:#{message["ts"]}" }
  end

  # Le balisage de Slack (mrkdwn) ramené à du texte lisible : les mentions
  # deviennent des noms, les liens gardent leur libellé et leur adresse. Les
  # fichiers ne voyagent pas (leurs URL exigent un jeton Slack) : leur nom reste
  # dans la ligne, pour qu'on sache qu'il y en avait un.
  def plain_text_of(message)
    t = message["text"].to_s.gsub(/<([^<>]+)>/) do
      cible, libelle = Regexp.last_match(1).split("|", 2)
      case cible
      when /\A@(\w+)\z/ then "@#{slack_name(Regexp.last_match(1))}"
      when /\A#\w+\z/ then "##{libelle || cible.delete_prefix("#")}"
      when /\A!(channel|here|everyone)\z/ then "@#{Regexp.last_match(1)}"
      when /\A!/ then libelle.to_s
      else libelle.present? && libelle != cible ? "#{libelle} (#{cible})" : cible
      end
    end
    t = Legacy::SlackEmojis.convert_names(CGI.unescapeHTML(t))
    fichiers = Array(message["files"]).filter_map { |f| f["name"].presence || f["title"].presence }
    [ t.strip.presence, *fichiers.map { |n| "📎 #{n}" } ].compact.join("\n")
  end

  def slack_name(slack_id)
    authors[slack_id].then { |u| u.respond_to?(:display_name) ? u.display_name : nil } ||
      slack_users[slack_id]&.then { |u| u.dig("profile", "real_name").presence || u["real_name"].presence || u["name"] } ||
      slack_id
  end

  def slack_users
    @slack_users ||= Array(read_json("users.json")).index_by { |u| u["id"] }
  end

  # Tous les messages d'un canal, réponses de fil comprises, dans l'ordre du
  # temps — c'est ce qui aplatit les fils (règle 3).
  def channel_messages(canal)
    slack_files.select { |f| f.start_with?("#{canal.nom}/") && f.end_with?(".json") }
            .flat_map { |f| Array(read_json(f)) }
            .select { |m| m["type"] == "message" && m["ts"].present? }
            .uniq { |m| m["ts"] }
            .sort_by { |m| m["ts"].to_f }
  end

  # L'export se lit tel qu'il arrive : un ZIP, ou le dossier où on l'a décompressé.
  def slack_files
    @files ||= if File.directory?(@export)
      Dir.glob("**/*", base: @export).select { |f| File.file?(File.join(@export, f)) }
    else
      zip_entries.keys
    end
  end

  def read_json(chemin)
    contenu = if File.directory?(@export)
      path = File.join(@export, chemin)
      File.read(path) if File.exist?(path)
    else
      zip_entries[chemin]&.get_input_stream&.read
    end
    contenu && JSON.parse(contenu)
  end

  # Ouvert une fois : un export de plusieurs années compte des milliers de
  # fichiers, et rouvrir l'archive pour chacun relirait son index à chaque fois.
  def zip = @zip ||= Zip::File.open(@export)

  # Les noms d'entrée, en UTF-8. L'export de Slack n'arme pas le drapeau UTF-8
  # du ZIP : rubyzip rend alors « gt-économique/… » en binaire, qui ne se
  # compare à aucun nom de canal — et le canal paraîtrait absent de l'export.
  def zip_entries
    @zip_entries ||= zip.entries.select(&:file?).to_h { |e| [ e.name.dup.force_encoding(Encoding::UTF_8), e ] }
  end
end
