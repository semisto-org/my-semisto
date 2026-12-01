# ISC-1174 (#1186) — NOVA RÉDIGE L'ISSUE NOCTURNE, AVEC FABLE.
#
# Michael, 2026-09-09, décision 4 : « la rédaction de l'issue doit être effectuée
# par Nova avec le modèle Fable ». Ce qu'elle remplace : quelqu'un qui relit une
# demande d'utilisateur, ouvre le dépôt, cherche les fichiers concernés, et écrit
# à la main les six sections qu'exige la porte `agent:ready` du moteur nocturne
# (`~/code/nightly/README.md`). Un quart d'heure par demande, et la demande
# attendait ce quart d'heure.
#
# ── CE QUI EST ICI, ET CE QUI N'Y EST PAS ────────────────────────────────────
# Ici : le PROMPT (ce que Nova sait de la demande et du dépôt), le GABARIT (les
# six sections), les RÈGLES (jamais de numéro d'ISC, libellés FR, citer la
# personne mot pour mot) et la PORTE DE COMPLÉTUDE — la relecture locale qui dit
# si le texte produit passerait le gate GitHub. Rien de GitHub : cet objet ne
# crée aucune issue, ne pose aucune étiquette. Il RÉDIGE, le job décide.
#
# Un objet à part, comme `NovaTriagePrompt` (B5), et pour la même raison : c'est
# LUI qu'on relit quand une issue rédigée part de travers, et un prompt noyé
# dans un job ne se relit pas.
class BuilderIssueDrafter
  # ISC-1174 — LA PORTE DE COMPLÉTUDE, miroir de `templates/agent-ready-gate.yml`
  # du moteur nocturne. Les intitulés sont cherchés sans accent et sans casse :
  # « Critères d'acceptation », « CRITERES D'ACCEPTATION » et « Criteres
  # d'acceptation » sont le même titre, et refuser une issue pour un accent
  # aurait été une porte qui joue contre son camp.
  #
  # La clé est l'AIGUILLE cherchée, la valeur le nom qu'on cite aux bâtisseurs
  # quand elle manque.
  SECTIONS = {
    "contexte" => "Contexte / problème",
    "criteres d'acceptation" => "Critères d'acceptation",
    "perimetre" => "Périmètre (in / out)",
    "zones de code" => "Zones de code concernées",
    "strategie de test" => "Stratégie de test",
    "definition of done" => "Definition of Done"
  }.freeze

  # Une case à cocher, au moins. Sans elle, l'agent nocturne n'a rien à prouver
  # et rien à cocher : l'issue n'est pas actionnable, quelle que soit la qualité
  # de sa prose.
  CASE_A_COCHER = /^\s*[-*]\s+\[\s\]/

  # Le corps du modèle commence par une ligne `TITRE:` qu'on retire. Un titre
  # demandé DANS le texte plutôt que par un second appel : un appel de plus à
  # Fable pour huit mots coûterait autant que la rédaction entière.
  MARQUEUR_TITRE = /\ATITRE\s*:\s*(.+)$/i

  MAX_TOKENS = 16_000
  READ_TIMEOUT = 600
  EFFORT = "high".freeze

  # Ce que Nova a produit, et ce que la porte en dit. `failure` est renseigné
  # quand le modèle n'a rien rendu d'exploitable (refus, panne, clé absente) :
  # l'appelant ne doit pas avoir à distinguer une chaîne d'échec d'un texte.
  Brouillon = Struct.new(:title, :body, :missing, :failure, keyword_init: true) do
    def complete? = failure.blank? && body.present? && missing.empty?
    def failed? = failure.present?
  end

  # Les réponses de `NovaBrain.respond` qui ne sont PAS un texte rédigé. Elles
  # ne lèvent pas (`respond` rescue tout et rend une phrase française), donc on
  # les reconnaît — sans quoi une panne d'API serait publiée comme une issue.
  def self.echecs
    [ NovaBrain::PLACEHOLDER, I18n.t("nova.failure.generic"), I18n.t("nova.failure.timeout") ]
  end

  def initialize(demande, client: GithubClient.new)
    @demande = demande
    @recording = demande.recording
    @client = client
  end

  attr_reader :demande, :recording, :client

  # Le tour complet : prompt → Fable → porte de complétude.
  def draft
    outils = BuilderRepoTools.new(client: client)
    texte = appeler(outils)
    return Brouillon.new(missing: [], failure: texte.to_s.presence || "réponse vide") if echec?(texte)

    titre, corps = decouper(texte)
    Brouillon.new(title: titre, body: corps, missing: sections_manquantes(corps))
  rescue NovaBrain::Refused => e
    Brouillon.new(missing: [], failure: "refus du modèle (#{e.message})")
  end

  # ── LA PORTE ────────────────────────────────────────────────────────────────

  # Les sections ABSENTES, nommées. Vide = le texte passerait le gate. La case à
  # cocher est traitée comme une section de plus : c'est une exigence du gate au
  # même titre, et la citer par son nom évite un second code de retour.
  def sections_manquantes(corps)
    plat = sans_accents(corps.to_s).downcase
    manquantes = SECTIONS.filter_map { |aiguille, nom| nom unless plat.include?(aiguille) }
    manquantes << "au moins une case « - [ ] »" unless corps.to_s.match?(CASE_A_COCHER)
    manquantes
  end

  # Le titre de l'issue : celui qu'a écrit Fable, SUFFIXÉ du numéro de la
  # demande. Jamais un numéro d'ISC (ils sont réservés à la main dans les titres
  # d'issues, et une allocation automatique entrerait en collision) : « (Builder
  # #42) » dit d'où vient l'issue et n'entre en collision avec rien.
  def self.titre_complet(titre, demande) = "#{titre} (Builder ##{demande.id})"

  private

  def appeler(outils)
    NovaBrain.respond(
      prompt: prompt, context: "", hub: Hub.product!, project: Project.builder,
      actor: User.nova, tools: outils, extra_system: NovaBuilderVoice.prompt,
      model: :drafting, effort: EFFORT, max_tokens: MAX_TOKENS, read_timeout: READ_TIMEOUT,
      task: "drafting"
    )
  end

  def echec?(texte) = texte.blank? || self.class.echecs.include?(texte.to_s.strip)

  def decouper(texte)
    lignes = texte.to_s.strip.lines
    titre = nil
    if (m = lignes.first.to_s.match(MARQUEUR_TITRE))
      titre = m[1].strip
      lignes = lignes.drop(1)
    end
    [ (titre.presence || recording&.title.to_s), lignes.join.strip ]
  end

  # ── LE PROMPT ───────────────────────────────────────────────────────────────

  def prompt
    [ consigne, gabarit, regles, dossier, conventions ].compact.join("\n\n")
  end

  def consigne
    <<~TXT.strip
      Tu rédiges une ISSUE GITHUB pour un agent d'ingénierie autonome qui travaille la nuit,
      seul, sans pouvoir poser de question. Il n'aura QUE ton issue et le dépôt.
      Une issue incomplète lui fait perdre sa nuit.

      Tu écris EN FRANÇAIS, en markdown, avec les six sections du gabarit ci-dessous,
      dans cet ordre, avec ces intitulés exacts.

      Commence ta réponse par une seule ligne « TITRE: … » (le titre de l'issue, une phrase
      courte à l'impératif ou au substantif, sans numéro), puis le corps de l'issue.
      N'écris rien d'autre : pas de préambule, pas de conclusion, pas de bloc de code
      qui envelopperait l'issue entière.

      Avant d'écrire, SERS-TOI DES OUTILS (repo_tree, repo_search, repo_file) pour vérifier
      les fichiers que tu comptes citer. Ne nomme jamais un fichier que tu n'as pas vu.
    TXT
  end

  def gabarit
    <<~TXT.strip
      GABARIT — les six sections obligatoires, avec ces intitulés :

      ## Contexte / problème
      Ce qui coince aujourd'hui, et pour qui. CITE LE RETOUR DE LA PERSONNE MOT POUR MOT
      (entre guillemets) : c'est ce qui permet de vérifier plus tard qu'on a répondu à SA demande.

      ## Critères d'acceptation
      Des cases `- [ ]` ATOMIQUES, vérifiables une par une. Chacune dit un fait observable,
      jamais une intention.

      ## Périmètre (in / out)
      **In :** ce qui est dans la tranche. **Out :** ce qu'on ne fait PAS, explicitement.

      ## Zones de code concernées
      Des CHEMINS DE FICHIERS RÉELS, vérifiés par tes outils, avec ce qu'il faut y faire.

      ## Stratégie de test
      Quels tests (modèle, intégration, système), sur quels cas, et ce qu'ils prouvent.

      ## Definition of Done
      Ce qui doit être vrai pour fermer : suite verte, rubocop, libellés FR, captures, etc.
    TXT
  end

  def regles
    <<~TXT.strip
      RÈGLES DURES :
      • JAMAIS de numéro d'ISC dans le titre ni dans le corps — les numéros sont réservés
        à la main, et un numéro inventé entrerait en collision.
      • Les libellés d'interface sont EN FRANÇAIS, d'après le design ; jamais l'anglais
        de Basecamp recopié tel quel.
      • Les URLs et les routes restent en anglais ; les textes affichés sont en français.
      • Ne promets aucun délai, ne parle pas au nom de l'équipe.
      • Ne propose aucune migration destructive.
    TXT
  end

  # Tout ce que l'on sait de la demande — c'est la matière, et rien d'autre ne
  # peut la remplacer. Les commentaires du fil comptent autant que le corps : la
  # moitié de ce qu'on comprend d'une demande arrive dans la conversation qui
  # suit.
  def dossier
    lignes = [ "LA DEMANDE — ce qu'une personne de Semisto a écrit dans le Terranova Builder :" ]
    lignes << "Titre : #{recording&.title}"
    lignes << "Type : #{I18n.t("builder.kinds.#{demande.kind}.label", default: demande.kind)}"
    lignes << "Déposée par : #{recording&.creator&.full_name}"
    lignes << "Voix « moi aussi » : #{demande.votes_count}"
    lignes << "Écran : #{demande.screen}" if demande.screen.present?
    lignes << "Route : #{demande.route}" if demande.route.present?
    lignes << "Page : #{demande.page_url}" if demande.page_url.present?
    lignes << "Hub d'origine : #{demande.origin_hub&.name}" if demande.origin_hub
    lignes << "Appareil : #{demande.user_agent}" if demande.user_agent.present?
    lignes << "Étiquettes : #{demande.tags.map(&:name).sort.join(", ")}" if demande.tags.any?
    lignes << "\nCe qu'elle a écrit :\n#{texte(demande.body)}"
    lignes << notes_internes
    lignes << fil
    lignes << doublons
    lignes.compact.join("\n")
  end

  def notes_internes
    notes = texte(demande.builder_notes)
    return nil if notes.blank?

    "\nNotes internes de l'équipe (ne les cite pas telles quelles) :\n#{notes}"
  end

  def fil
    commentaires = recording&.comments&.includes(:creator)&.order(:created_at).to_a
    return nil if commentaires.blank?

    corps = commentaires.map do |c|
      "— #{c.creator&.full_name} : #{texte(c.recordable&.body)}"
    end.join("\n")
    "\nLa conversation qui a suivi (elle compte autant que la demande) :\n#{corps}"
  end

  def doublons
    absorbees = demande.duplicates.includes(:recording).to_a
    return nil if absorbees.empty?

    corps = absorbees.map { |d| "— « #{d.recording&.title} » : #{texte(d.body)}" }.join("\n")
    "\nD'autres personnes ont demandé la même chose :\n#{corps}"
  end

  # Le `CLAUDE.md` du dépôt : les invariants que l'agent nocturne devra tenir.
  # Lu par le client et non recopié ici — il bouge, et une copie se périme.
  # Absent (dépôt injoignable, pas de jeton) : on continue sans, l'issue sera
  # simplement moins précise, et c'est très préférable à pas d'issue du tout.
  def conventions
    fichier = client.contents("CLAUDE.md")
    return nil if fichier.nil?

    contenu = fichier[:content].to_s.dup.force_encoding(Encoding::UTF_8)
    return nil unless contenu.valid_encoding?

    "LES CONVENTIONS DU DÉPÔT (CLAUDE.md) — l'agent nocturne devra les tenir :\n#{contenu[0, 20_000]}"
  rescue GithubClient::NotConfigured, GithubClient::Error
    nil
  end

  def texte(rich) = rich&.to_plain_text.to_s.strip

  def sans_accents(texte) = texte.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
end
