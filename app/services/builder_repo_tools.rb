# ISC-1174 (#1186) — LES TROIS OUTILS DE LECTURE DU DÉPÔT, BORNÉS.
#
# Rédiger une issue nocturne complète demande de NOMMER des fichiers réels :
# « Zones de code concernées » avec des chemins qui existent, et une stratégie de
# test qui vise les bons bancs. Un modèle qui ne lit pas le dépôt invente ces
# chemins — et une issue qui envoie l'agent nocturne vers `app/models/foo.rb`
# lui fait perdre sa nuit.
#
# ── POURQUOI DES BORNES, ET POURQUOI CELLES-LÀ ───────────────────────────────
# Le dépôt fait plusieurs mégaoctets. Sans plafond, une rédaction peut lire
# vingt fichiers de mille lignes, coûter dix dollars et pousser le reste du
# prompt hors de la fenêtre. Deux bornes, pas une :
#   • 25 APPELS — au-delà, le modèle ne cherche plus, il erre ;
#   • 80 000 CARACTÈRES lus au total — c'est la taille qui compte pour la
#     facture et pour la fenêtre, et un seul gros fichier peut l'épuiser à lui
#     seul là où vingt appels ne l'auraient pas fait.
#
# Épuisées, elles ne lèvent PAS : l'outil répond « budget épuisé, rédige avec ce
# que tu sais ». Une exception aurait fait perdre tout le travail déjà fait,
# alors qu'une rédaction fondée sur douze fichiers lus est très largement
# suffisante.
#
# Le contrat (`definitions` / `execute`) est celui de `NovaTools` : c'est ce que
# `NovaBrain.run` sait manipuler, et il n'y a aucune raison d'en inventer un
# second.
class BuilderRepoTools
  MAX_APPELS = 25
  MAX_CARACTERES = 80_000
  # Un fichier plus long que ça est tronqué : au-delà, ce ne sont plus des
  # repères pour rédiger, c'est du remplissage.
  MAX_FICHIER = 20_000

  BUDGET_EPUISE = "Budget de lecture épuisé — rédige l'issue avec ce que tu sais déjà.".freeze

  attr_reader :appels, :caracteres, :fichiers_lus

  def initialize(client:, ref: nil)
    @client = client
    @ref = ref
    @appels = 0
    @caracteres = 0
    @fichiers_lus = []
  end

  def definitions
    [
      outil("repo_search",
            "Cherche du code dans le dépôt Terranova par mots-clés (noms de classes, de méthodes, de clés i18n). Rend des CHEMINS de fichiers, pas leur contenu.",
            { q: { type: "string", description: "les mots-clés recherchés" } }, %w[q]),
      outil("repo_file",
            "Lit un fichier du dépôt Terranova par son chemin (ex. app/models/builder_request.rb). Tronqué au-delà de #{MAX_FICHIER} caractères.",
            { path: { type: "string", description: "chemin relatif à la racine du dépôt" } }, %w[path]),
      outil("repo_tree",
            "Liste ce que contient un répertoire du dépôt Terranova (fichiers et sous-répertoires).",
            { path: { type: "string", description: "chemin d'un répertoire, vide pour la racine" } })
    ]
  end

  def execute(name, input)
    input = (input || {}).with_indifferent_access
    return BUDGET_EPUISE if budget_epuise?

    @appels += 1
    case name
    when "repo_search" then chercher(input[:q])
    when "repo_file"   then lire(input[:path])
    when "repo_tree"   then lister(input[:path])
    else "Outil inconnu : #{name}"
    end
  rescue GithubClient::NotConfigured
    "Le dépôt n'est pas accessible d'ici — rédige avec ce que tu sais."
  rescue GithubClient::Error => e
    # Une lecture qui échoue ne casse PAS la rédaction : le modèle en est
    # informé et continue. C'est exactement ce qu'un humain ferait.
    Rails.logger.warn("[BuilderRepoTools] #{name} en échec : #{e.message}")
    "Lecture impossible (#{e.status || "réseau"}) — continue sans ce fichier."
  end

  def budget_epuise? = @appels >= MAX_APPELS || @caracteres >= MAX_CARACTERES

  private

  def chercher(q)
    return "Il manque les mots-clés." if q.blank?

    resultats = @client.search_code(q.to_s)
    return "Aucun fichier ne correspond à « #{q} »." if resultats.empty?

    compter(resultats.length * 40)
    resultats.first(20).map { |r| r[:path] }.join("\n")
  end

  def lire(path)
    return "Il manque le chemin." if path.blank?

    fichier = @client.contents(path.to_s, ref: @ref)
    return "Ce fichier n'existe pas : #{path}" if fichier.nil?

    texte = fichier[:content].to_s.dup.force_encoding(Encoding::UTF_8)
    return "Ce fichier n'est pas du texte : #{path}" unless texte.valid_encoding?

    tronque = texte.length > MAX_FICHIER
    texte = texte[0, MAX_FICHIER] if tronque
    compter(texte.length)
    @fichiers_lus << fichier[:path]
    "#{fichier[:path]}#{tronque ? " (tronqué)" : ""}\n\n#{texte}"
  end

  def lister(path)
    entrees = @client.tree(path.to_s, ref: @ref)
    return "Rien à cet endroit : #{path.presence || "(racine)"}" if entrees.empty?

    lignes = entrees.map { |e| "#{e[:type] == "dir" ? "📁" : "  "} #{e[:path]}" }.join("\n")
    compter(lignes.length)
    lignes
  end

  def compter(taille) = @caracteres += taille.to_i

  def outil(name, description, properties, required = [])
    { name: name, description: description,
      input_schema: { type: "object", properties: properties, required: required } }
  end
end
