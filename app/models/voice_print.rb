# T7 Réunions (ISC-825/D16, #997) — L'EMPREINTE VOCALE d'une personne dans UN
# hub. Ce modèle ne calcule aucune empreinte : il ne fait que les garder, les
# comparer et les enrichir. Tout ce qui produit des vecteurs vit dans
# `Transcription::`.
#
# ── L'ENCODEUR N'EST PAS FIGÉ, ET C'EST GÉRÉ ────────────────────────────────
# Cette note disait « encodeur figé (eres2net 512-d, verdict du spike ISC-809) ».
# Il a changé le 2026-09-04 : eres2net était entraîné sur des voix chinoises
# uniquement et rendait 63 voix pour une réunion à trois (mesures en tête de
# `script/transcription/diarize.py`). Deux empreintes calculées par des encodeurs
# différents ne sont PAS comparables — un cosinus entre elles ne veut rien dire.
#
# Ce qui protège aujourd'hui : les deux encodeurs n'ont pas la même dimension de
# vecteur, et `cosine` rend 0,0 dès que les tailles diffèrent — une empreinte de
# l'ancien monde n'est donc jamais reconnue, elle est ignorée. `absorb` repart du
# vecteur neuf pour la même raison. Et au moment du changement, la production ne
# portait AUCUNE empreinte enrôlée (vérifié : `VoicePrint.count == 0`) : le
# changement ne coûtait rien.
#
# Ce qui ne protégerait PAS : un futur encodeur de MÊME dimension. Le jour où
# l'on en change encore, il faudra soit purger, soit marquer l'encodeur sur
# l'empreinte — la comparaison de dimension ne verrait rien passer.
#
# ── La règle qui ne se négocie pas : SCELLÉE AU HUB ──────────────────────────
# `recognize` ne regarde JAMAIS ailleurs que dans le hub qu'on lui passe, et la
# clé unique est (user, hub). Une même personne présente dans deux hubs y a deux
# empreintes indépendantes : reconnaître quelqu'un chez Semisto ne donne aucune
# prise pour le reconnaître ailleurs. C'est la décision D16 de Michael, posée au
# modèle — la seule porte par laquelle tout passe (écran, API, job, console).
#
# ── L'enrichissement (D16) ──────────────────────────────────────────────────
# Chaque attribution CONFIRMÉE par un humain nourrit l'empreinte : moyenne
# pondérée par le nombre d'échantillons déjà agrégés, puis renormalisation. Une
# empreinte ne se remplace donc jamais d'un coup — elle converge. Et comme
# c'est la correction humaine qui enrôle, une reconnaissance fausse se répare
# toute seule à la réunion suivante.
class VoicePrint < ApplicationRecord
  # Le SEUIL de pré-attribution. 0,55 est le point de départ arrêté par le
  # spike : sur son échantillon (voix très contrastées, aucun chevauchement) la
  # marge mesurée était de 0,66 — un PLAFOND, pas une norme. Un micro
  # d'ambiance dégradera l'écart ; le seuil se remonte alors sans redéployer,
  # par la variable d'environnement.
  DEFAULT_THRESHOLD = 0.55

  belongs_to :user
  belongs_to :hub

  validates :embedding, presence: true
  validates :user_id, uniqueness: { scope: :hub_id }

  def self.threshold
    valeur = ENV["VOICE_PRINT_THRESHOLD"].to_f
    valeur.positive? ? valeur : DEFAULT_THRESHOLD
  end

  # Similarité cosinus de deux vecteurs. Retourne 0.0 pour tout ce qui n'est pas
  # comparable (tailles différentes, vecteur nul, valeurs manquantes) plutôt
  # qu'une exception : une empreinte incomparable n'est pas une erreur, c'est
  # simplement une non-reconnaissance — et le geste humain reste disponible.
  def self.cosine(a, b)
    a = Array(a).map(&:to_f)
    b = Array(b).map(&:to_f)
    return 0.0 if a.empty? || a.size != b.size

    produit = a.each_with_index.sum { |v, i| v * b[i] }
    norme = Math.sqrt(a.sum { |v| v * v }) * Math.sqrt(b.sum { |v| v * v })
    return 0.0 if norme.zero?

    produit / norme
  end

  # LA reconnaissance (ISC-825) : la meilleure empreinte du hub au-dessus du
  # seuil, ou nil. `among:` borne les candidats — l'appelant passe les PRÉSENTS
  # RÉELS de la réunion : reconnaître quelqu'un qui n'était pas là serait une
  # erreur qu'aucun cosinus ne rattrape.
  #
  # Retourne [user, similarité] pour que l'appelant garde la trace du score.
  def self.recognize(embedding, hub:, among: nil)
    return nil if hub.nil? || Array(embedding).empty?

    portee = where(hub_id: hub.id)
    portee = portee.where(user_id: Array(among)) if among
    meilleur = portee.includes(:user).map { |print| [ print, cosine(embedding, print.embedding) ] }
                     .max_by(&:last)
    return nil if meilleur.nil? || meilleur.last < threshold

    [ meilleur.first.user, meilleur.last ]
  end

  # L'ENRÔLEMENT (D16) : la confirmation humaine crée l'empreinte, ou l'enrichit
  # si elle existe. Idempotent en nature — appeler deux fois avec le même
  # vecteur ne fait que resserrer la moyenne autour de lui.
  def self.enroll!(user:, hub:, embedding:)
    vecteur = Array(embedding).map(&:to_f)
    return nil if user.nil? || hub.nil? || vecteur.empty?

    print = find_or_initialize_by(user_id: user.id, hub_id: hub.id)
    print.absorb(vecteur)
    print.save!
    print
  end

  # Fusionne un nouvel échantillon dans la moyenne courante. Dimensions
  # différentes = changement d'encodeur : on repart du vecteur neuf plutôt que
  # de mélanger deux espaces qui ne veulent rien dire l'un pour l'autre.
  def absorb(vecteur)
    if embedding.blank? || dimensions != vecteur.size
      self.embedding = normalize(vecteur)
      self.dimensions = vecteur.size
      self.samples_count = 1
    else
      poids = samples_count.to_f
      moyenne = embedding.each_with_index.map { |v, i| ((v.to_f * poids) + vecteur[i]) / (poids + 1) }
      self.embedding = normalize(moyenne)
      self.samples_count = samples_count + 1
    end
    self.last_enrolled_at = Time.current
  end

  private

  def normalize(vecteur)
    norme = Math.sqrt(vecteur.sum { |v| v * v })
    return vecteur if norme.zero?

    vecteur.map { |v| v / norme }
  end
end
