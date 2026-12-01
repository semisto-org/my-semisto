# ISC-1167→1169 (#1185) — CE QU'ON DIT À NOVA QUAND UNE DEMANDE ARRIVE.
#
# Un objet à part, et pas trente lignes de chaînes dans le job : le prompt EST
# le produit ici. C'est lui qu'on relit quand le tri dérape, et lui qu'un test
# interroge (les demandes voisines doivent s'y trouver).
#
# Depuis le 2026-10-11, Nova ne répond plus à la personne (cf. `BuilderTriageJob`) :
# le prompt ne lui demande que des gestes d'outils, en coulisse.
#
# Il est écrit en markdown parce que c'est ce que le modèle lit le mieux, et en
# FRANÇAIS parce que tout ce que Nova produit ici est français.
class NovaTriagePrompt
  def initialize(demande:, recording:, auteur:, candidats: [])
    @demande = demande
    @recording = recording
    @auteur = auteur
    @candidats = Array(candidats)
  end

  attr_reader :demande, :recording, :auteur, :candidats

  def to_s
    [ entete, la_demande, les_voisines, les_etiquettes, ce_que_tu_fais ]
      .compact.join("\n\n")
  end

  private

  def entete
    "Quelqu'un vient de déposer une demande dans le Terranova Builder (l'endroit où l'équipe " \
    "dit ce qui manque et ce qui ne marche pas dans Terranova). Tu la tries EN COULISSE pour " \
    "l'équipe qui la traitera. Tu n'écris RIEN à la personne : personne ne t'a sollicitée ici."
  end

  def la_demande
    lignes = [ "## La demande",
               "Type choisi par la personne : #{libelle_du_type}",
               "Titre : #{recording.title}",
               "Déposée par : #{auteur.display_name}" ]
    lignes << "Écran concerné : #{demande.screen}" if demande.screen.present?
    lignes << "Elle travaille dans : #{demande.origin_hub.name}" if demande.origin_hub
    lignes << "\nCe qu'elle raconte :\n#{corps.presence || '(elle n’a rien écrit de plus que le titre)'}"
    lignes.join("\n")
  end

  # ISC-1168 — les voisines sont DONNÉES, pas cherchées : Nova ne décide pas du
  # périmètre de la comparaison, elle juge sur une liste déjà bornée.
  def les_voisines
    return nil if candidats.empty?

    lignes = candidats.map do |voisine|
      "- ##{voisine.id} « #{voisine.title} » — #{extrait(voisine)}"
    end
    "## Des demandes qui existent déjà\n\n#{lignes.join("\n")}\n\n" \
    "Si l'une d'elles demande EXACTEMENT LA MÊME CHOSE (le même écran ne suffit pas : " \
    "il faut la même demande), appelle l'outil report_duplicates avec son numéro. " \
    "Dans le doute, ne l'appelle pas."
  end

  # ISC-1169 — la liste des étiquettes EXISTANTES est donnée en toutes lettres.
  # Sans elle, le modèle invente des noms voisins (« mobile », « Mobile »,
  # « téléphone ») et le vocabulaire du Builder se dilue en trois jours.
  def les_etiquettes
    noms = Tag.where(hub_id: Hub.product!.id).order(:name).pluck(:name)
    return nil if noms.empty?

    "## Les étiquettes qui existent\n\n#{noms.join(', ')}\n\n" \
    "Pose-en au plus TROIS avec apply_tags, et seulement celles qui collent vraiment. " \
    "Tu n'en crées aucune. Si le type choisi par la personne te semble faux, dis-le avec " \
    "suggest_kind — tu ne le changes pas toi-même."
  end

  def ce_que_tu_fais
    <<~TEXTE.strip
      ## Ce que tu fais

      Uniquement des gestes d'outils (doublons, étiquettes, type), et seulement ceux qui s'imposent.
      Tu ne poses AUCUNE question et tu n'adresses aucun message à la personne : ce que tu
      écris en dehors des outils n'est montré à personne. Quand tu as fini, réponds #{NovaBrain::SILENCE}.
    TEXTE
  end

  def libelle_du_type
    I18n.t("builder.kinds.#{demande.kind}.label", default: demande.kind)
  end

  def corps = demande.body&.to_plain_text.to_s.strip.truncate(BuilderTriageJob::EXTRAIT_DU_CORPS)

  def extrait(voisine)
    texte = voisine.recordable&.body&.to_plain_text.to_s.strip.squish
    texte.presence&.truncate(160) || "(sans description)"
  end
end
