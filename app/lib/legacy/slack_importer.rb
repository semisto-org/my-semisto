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
  SOUS_TYPES_GARDES = [ nil, "thread_broadcast", "me_message", "file_share" ].freeze

  Canal = Data.define(:slack_id, :nom, :projet_nom)

  attr_reader :hub, :rapport

  def initialize(hub:, export:, correspondance:, maintenant: Time.current)
    @hub = hub
    @export = export.to_s
    @correspondance = correspondance.is_a?(Hash) ? correspondance : JSON.parse(File.read(correspondance))
    @maintenant = maintenant
    @rapport = []
  end

  # Tout ce qui empêcherait l'import de faire ce que la table promet. Vide = feu
  # vert. Lu AVANT toute écriture : un import à moitié fait vaut moins que rien.
  def problemes
    @problemes ||= begin
      liste = []
      canaux.each do |c|
        unless projet_pour(c)
          proches = projets_proches(c.projet_nom)
          liste << "Projet introuvable dans le hub #{hub.name} : « #{c.projet_nom} » (canal ##{c.nom})" +
                   (proches.any? ? " — proches : #{proches.map { |n| "« #{n} »" }.join(", ")}" : "")
        end
        liste << "Canal absent de l'export : ##{c.nom}" unless fichiers.any? { |f| f.start_with?("#{c.nom}/") }
      end
      personnes_associees.each do |p|
        liste << "Compte Terranova introuvable : #{p["email_terranova"]} (#{p["nom"]})" unless utilisateur_pour_email(p["email_terranova"])
      end
      anciens.each do |p|
        liste << "Ancien membre sans e-mail : #{p["nom"] || p["slack_id"]}" if adresse_de(p).empty?
      end
      liste
    end
  end

  # À blanc par défaut : on compte, on ne touche à rien.
  def importer!(a_blanc: true)
    raise ArgumentError, "Import impossible :\n  - #{problemes.join("\n  - ")}" if problemes.any?

    @comptes_crees = a_blanc ? anciens_a_creer.map { |p| adresse_de(p) } : creer_anciens!
    @rapport = canaux.map { |canal| importer_canal(canal, a_blanc:) }
  end

  # Les adresses des anciens membres qui n'avaient pas encore de compte.
  def comptes_crees = @comptes_crees || []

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
  # `telecharger` rend [io, content_type] ou lève ; injectable pour les tests.
  def rapatrier_fichiers!(a_blanc: true, telecharger: method(:telecharger_slack))
    raise ArgumentError, "Rapatriement impossible :\n  - #{problemes.join("\n  - ")}" if problemes.any?

    bilan = { fichiers: 0, deja_la: 0, rapatries: 0, sans_ligne: 0, indisponibles: 0, echecs: [], essai: nil }
    canaux.each do |canal|
      messages_du_canal(canal).each do |message|
        Array(message["files"]).each_with_index do |fichier, rang|
          bilan[:fichiers] += 1
          ref = "slack:#{canal.slack_id}:#{message["ts"]}"
          ligne = CampfireLine.find_by(import_ref: ref)
          next bilan[:sans_ligne] += 1 unless ligne

          cible = rang.zero? ? ligne : CampfireLine.find_by(import_ref: "#{ref}:#{rang}")
          next bilan[:deja_la] += 1 if cible&.attachment&.attached?

          url = adresse_du_fichier(fichier)
          next bilan[:indisponibles] += 1 unless url

          if a_blanc
            bilan[:essai] ||= essayer(fichier, url, telecharger)
            next
          end

          begin
            io, type = telecharger.call(url)
            joindre!(ligne, cible, rang, ref, fichier, io, type)
            bilan[:rapatries] += 1
          rescue => e
            bilan[:echecs] << "##{canal.nom} · #{nom_de_fichier(fichier)} : #{e.message}"
          end
        end
      end
    end
    bilan
  end

  private

  # Un fichier supprimé, masqué par la limite du plan gratuit (`hidden_by_limit`)
  # ou hébergé ailleurs (Google Drive…) n'a rien à télécharger chez Slack.
  def adresse_du_fichier(fichier)
    return nil if %w[tombstone hidden_by_limit external].include?(fichier["mode"])

    fichier["url_private_download"].presence || fichier["url_private"].presence
  end

  def nom_de_fichier(fichier) = fichier["name"].presence || fichier["title"].presence || fichier["id"].to_s

  def essayer(fichier, url, telecharger)
    telecharger.call(url)
    "OK (#{nom_de_fichier(fichier)})"
  rescue => e
    "ÉCHEC (#{nom_de_fichier(fichier)}) : #{e.message}"
  end

  def joindre!(ligne, cible, rang, ref, fichier, io, type)
    nom = nom_de_fichier(fichier)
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
  def telecharger_slack(url, redirections: 5)
    uri = URI(url)
    requete = Net::HTTP::Get.new(uri)
    requete["Authorization"] = "Bearer #{ENV["SLACK_TOKEN"]}" if ENV["SLACK_TOKEN"].present? && uri.host.to_s.end_with?("slack.com")
    reponse = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 120) do |http|
      http.request(requete)
    end
    case reponse
    when Net::HTTPRedirection
      raise "trop de redirections" if redirections.zero?

      telecharger_slack(URI.join(url, reponse["location"]).to_s, redirections: redirections - 1)
    when Net::HTTPSuccess
      type = reponse.content_type.to_s
      raise "Slack a répondu une page HTML (lien révoqué ou jeton refusé)" if type == "text/html"

      [ StringIO.new(reponse.body), type ]
    else
      raise "HTTP #{reponse.code}"
    end
  end


  def canaux
    @canaux ||= Array(@correspondance["canaux"]).select { |c| c["decision"] == "existant" }
                                               .map { |c| Canal.new(slack_id: c["slack_id"], nom: c["nom"], projet_nom: c["projet"].to_s.strip) }
  end

  def personnes_associees = Array(@correspondance["personnes"]).select { |p| p["decision"] == "associer" }
  def anciens = Array(@correspondance["personnes"]).select { |p| p["decision"] == "ancien" }

  # L'adresse d'un ancien : celle que la table donne, sinon celle de Slack.
  def adresse_de(personne)
    (personne["email_terranova"].presence || utilisateurs_slack[personne["slack_id"]]&.dig("profile", "email")).to_s.strip.downcase
  end

  def ancien_existant(personne)
    adresse = adresse_de(personne)
    return nil if adresse.empty?

    User.find_by("lower(email_address) = ?", adresse) ||
      User.joins(:email_aliases).find_by("lower(user_email_aliases.email_address) = ?", adresse)
  end

  def anciens_a_creer = anciens.reject { |p| ancien_existant(p) }

  # Un compte nu : aucune adhésion à un hub (donc aucun accès), un mot de passe
  # que personne ne connaît, et aucun e-mail — la création d'un User n'en
  # envoie pas, seule une invitation le ferait.
  def creer_anciens!
    anciens_a_creer.map do |p|
      slack = utilisateurs_slack[p["slack_id"]] || {}
      nom = p["nom"].presence || slack.dig("profile", "real_name").presence || slack["real_name"].presence || slack["name"]
      User.create!(email_address: adresse_de(p), full_name: nom, password: SecureRandom.hex(24)).email_address
    end.tap { @auteurs = nil }
  end

  # slack_id → User, pour les personnes associées et les anciens (`:a_creer`
  # tant qu'un passage à blanc n'a pas créé leur compte). Une personne
  # « ignorer », un bot ou un compte absent de la table n'a PAS d'auteur : ses
  # messages sont comptés comme écartés, jamais attribués à quelqu'un d'autre.
  def auteurs
    @auteurs ||= personnes_associees.to_h { |p| [ p["slack_id"], utilisateur_pour_email(p["email_terranova"]) ] }
                                    .merge(anciens.to_h { |p| [ p["slack_id"], ancien_existant(p) || :a_creer ] }).compact
  end

  # L'adresse du compte, OU une adresse qu'il a absorbée lors d'une fusion
  # (#549) — c'est ce qui fait que « julie@ » retrouve « j.durieux@ ».
  def utilisateur_pour_email(email)
    adresse = email.to_s.strip.downcase
    return nil if adresse.empty?

    hub.users.find_by("lower(users.email_address) = ?", adresse) ||
      hub.users.joins(:email_aliases).find_by("lower(user_email_aliases.email_address) = ?", adresse)
  end

  # Le projet que la table nomme, retrouvé sans tenir compte de la casse, des
  # accents ni de la ponctuation : la table a été saisie à la main, et
  # « Jardins d Ici » doit trouver « Jardins d'Ici ». « QG » sans projet de ce nom est le QG du
  # hub, quel que soit son nom (il naît « HQ », `Hub#ensure_hq!`).
  def projet_pour(canal)
    cle = cle_de_nom(canal.projet_nom)
    @projets_par_cle ||= hub.projects.order(:id).group_by { |p| cle_de_nom(p.name) }
    @projets_par_cle[cle]&.first || (hub.hq_project if %w[qg hq].include?(cle))
  end

  # Les projets dont le nom partage un mot (4 lettres et plus) avec celui de la
  # table : de quoi corriger la table sans aller fouiller la base.
  def projets_proches(nom)
    mots = I18n.transliterate(nom.to_s).downcase.scan(/[a-z0-9]{4,}/)
    return [] if mots.empty?

    hub.projects.order(:name).pluck(:name).select { |n| mots.any? { |m| cle_de_nom(n).include?(m) } }.first(5)
  end

  def cle_de_nom(nom) = I18n.transliterate(nom.to_s).downcase.gsub(/[^a-z0-9]/, "")

  def importer_canal(canal, a_blanc:)
    projet = projet_pour(canal)
    messages = messages_du_canal(canal)
    gardes, ecartes = messages.partition { |m| SOUS_TYPES_GARDES.include?(m["subtype"]) && auteurs.key?(m["user"]) }
    salon, origine = a_blanc ? salon_prevu(canal, projet) : salon_pour(canal, projet)

    importes = 0
    unless a_blanc
      lignes = gardes.filter_map { |m| ligne(salon.recordable, canal, m) }
      lignes.each_slice(1000) do |lot|
        importes += CampfireLine.insert_all(lot, unique_by: :index_campfire_lines_on_import_ref, returning: %w[id]).length
      end
      abonner_et_marquer_lu(salon, projet)
    end

    { canal: "##{canal.nom}", projet: projet.name, salon: origine,
      messages: messages.size, a_importer: gardes.size, importes:, ecartes: ecartes.size }
  end

  # Le salon où verser le canal, sans rien écrire (pour le passage à blanc).
  def salon_prevu(canal, projet)
    existant = salon_existant(canal, projet)
    existant ? [ existant, "existant" ] : [ nil, "à créer : #{canal.nom}" ]
  end

  def salon_pour(canal, projet)
    existant = salon_existant(canal, projet)
    return [ existant, "existant" ] if existant

    tool = projet.install_tool!(kind: "campfire", name: canal.nom, creator: createur_pour(projet))
    [ tool.root_recording, "créé : #{canal.nom}" ]
  end

  # Un canal seul vers son projet se verse dans l'unique Chat qui y est déjà.
  # Sinon (plusieurs canaux, ou plusieurs Chats) : le salon qui porte le nom du
  # canal — celui qu'un premier passage a créé, ce qui rend l'import rejouable.
  def salon_existant(canal, projet)
    chats = projet.tools.where(kind: "campfire").includes(:root_recording).to_a
    seul_canal = canaux.count { |c| projet_pour(c)&.id == projet.id } == 1
    return chats.first.root_recording if seul_canal && chats.one?

    chats.find { |t| (t.name.presence || t.root_recording&.title).to_s.casecmp?(canal.nom) }&.root_recording
  end

  def createur_pour(projet)
    projet.creator || hub.memberships.find_by(role: "admin")&.user
  end

  def abonner_et_marquer_lu(salon, projet)
    projet.members.reject(&:ai?).each do |membre|
      salon.subscribe!(membre)
      CampfireRead.touch_read(user: membre, campfire: salon.recordable, at: @maintenant)
    end
  end

  def ligne(campfire, canal, message)
    corps = texte(message)
    return nil if corps.blank?

    a = Time.zone.at(message["ts"].to_f)
    { campfire_id: campfire.id, creator_id: auteurs.fetch(message["user"]).id, body: corps,
      created_at: a, updated_at: a, import_ref: "slack:#{canal.slack_id}:#{message["ts"]}" }
  end

  # Le balisage de Slack (mrkdwn) ramené à du texte lisible : les mentions
  # deviennent des noms, les liens gardent leur libellé et leur adresse. Les
  # fichiers ne voyagent pas (leurs URL exigent un jeton Slack) : leur nom reste
  # dans la ligne, pour qu'on sache qu'il y en avait un.
  def texte(message)
    t = message["text"].to_s.gsub(/<([^<>]+)>/) do
      cible, libelle = Regexp.last_match(1).split("|", 2)
      case cible
      when /\A@(\w+)\z/ then "@#{nom_slack(Regexp.last_match(1))}"
      when /\A#\w+\z/ then "##{libelle || cible.delete_prefix("#")}"
      when /\A!(channel|here|everyone)\z/ then "@#{Regexp.last_match(1)}"
      when /\A!/ then libelle.to_s
      else libelle.present? && libelle != cible ? "#{libelle} (#{cible})" : cible
      end
    end
    t = Legacy::SlackEmojis.convertir(CGI.unescapeHTML(t))
    fichiers = Array(message["files"]).filter_map { |f| f["name"].presence || f["title"].presence }
    [ t.strip.presence, *fichiers.map { |n| "📎 #{n}" } ].compact.join("\n")
  end

  def nom_slack(slack_id)
    auteurs[slack_id].then { |u| u.respond_to?(:display_name) ? u.display_name : nil } ||
      utilisateurs_slack[slack_id]&.then { |u| u.dig("profile", "real_name").presence || u["real_name"].presence || u["name"] } ||
      slack_id
  end

  def utilisateurs_slack
    @utilisateurs_slack ||= Array(lire_json("users.json")).index_by { |u| u["id"] }
  end

  # Tous les messages d'un canal, réponses de fil comprises, dans l'ordre du
  # temps — c'est ce qui aplatit les fils (règle 3).
  def messages_du_canal(canal)
    fichiers.select { |f| f.start_with?("#{canal.nom}/") && f.end_with?(".json") }
            .flat_map { |f| Array(lire_json(f)) }
            .select { |m| m["type"] == "message" && m["ts"].present? }
            .uniq { |m| m["ts"] }
            .sort_by { |m| m["ts"].to_f }
  end

  # L'export se lit tel qu'il arrive : un ZIP, ou le dossier où on l'a décompressé.
  def fichiers
    @fichiers ||= if File.directory?(@export)
      Dir.glob("**/*", base: @export).select { |f| File.file?(File.join(@export, f)) }
    else
      entrees_zip.keys
    end
  end

  def lire_json(chemin)
    contenu = if File.directory?(@export)
      path = File.join(@export, chemin)
      File.read(path) if File.exist?(path)
    else
      entrees_zip[chemin]&.get_input_stream&.read
    end
    contenu && JSON.parse(contenu)
  end

  # Ouvert une fois : un export de plusieurs années compte des milliers de
  # fichiers, et rouvrir l'archive pour chacun relirait son index à chaque fois.
  def zip = @zip ||= Zip::File.open(@export)

  # Les noms d'entrée, en UTF-8. L'export de Slack n'arme pas le drapeau UTF-8
  # du ZIP : rubyzip rend alors « gt-économique/… » en binaire, qui ne se
  # compare à aucun nom de canal — et le canal paraîtrait absent de l'export.
  def entrees_zip
    @entrees_zip ||= zip.entries.select(&:file?).to_h { |e| [ e.name.dup.force_encoding(Encoding::UTF_8), e ] }
  end
end
