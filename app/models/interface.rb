# ISC-201/230 — le registre des « apps » de la constellation (Semisto OS). Un seul
# login puis un switcher. Projecto vit à la racine et reste accessible à tout User
# (Membership) ; les autres exigent un InterfaceGrant (#124) ; /network est réservé
# aux superadmins. Ce n'est PAS un modèle ActiveRecord (pas de table).
module Interface
  # Ordre d'affichage dans le switcher.
  SHELLS = %w[projecto financio administratio contacto planto conceptio academio nurserio builder network].freeze
  GRANT_SHELLS = %w[financio administratio contacto conceptio academio nurserio].freeze # cf. InterfaceGrant (écriture)
  SUPERADMIN_SHELLS = %w[network].freeze
  # Phase 7 — apps dont la LECTURE est ouverte à tout User connecté (le grant ne
  # gouverne alors que l'ÉCRITURE, vérifiée dans le contrôleur). Planto = catalogue
  # botanique global consultable par tous ; l'édition (inline/batch) exige le grant
  # planto (global). Projecto reste ouvert par Membership (ISC-203).
  # ISC-1135 — le Terranova Builder rejoint Planto : sa LECTURE est ouverte à
  # tout utilisateur connecté (déposer une demande, lire celles des autres,
  # commenter, booster, mettre en favori). Le grant `builder` ne gouverne que les
  # pouvoirs de TRAITEMENT — statuts, tags, fusion, notes internes (B3/B4).
  READ_OPEN_SHELLS = %w[projecto planto builder].freeze
  # Refonte, étape 1 (Michael, 2026-10-14) — LES APPS GELÉES. La pépinière n'a
  # pas de saison de vente prévue d'ici le printemps 2027, et le Builder cède
  # la place aux messages directs à Michael. Elles quittent le sélecteur, rien
  # de plus : leurs droits (`accessible?`), leurs routes et leurs données ne
  # bougent pas, une adresse directe les ouvre toujours. Dégeler = retirer la
  # clé d'ici.
  # Étape 8 (Michael, 2026-10-18) — Planto rejoint les apps gelées : la base de
  # plantes vit désormais dans Semisto Terranova (`Plant::Gel`).
  FROZEN_SHELLS = %w[nurserio builder planto].freeze
  # Les apps passées ENTIÈREMENT en v2 : leur racine mène à l'app React
  # (/app/...) et plus aucun écran Rails ne porte leur coquille (barre
  # permanente, fil, My Bar). Finances depuis F8 (/financio → /app/finances).
  # Elles restent dans le sélecteur et gardent leurs droits ; seules les
  # sondes de la coquille Rails les sautent, et vérifient à la place que leur
  # racine mène bien à la v2.
  SPA_SHELLS = %w[financio].freeze

  # Chemin racine de l'app (Projecto = racine, décision « pas de sous-domaines internes »).
  def self.path(key)
    key.to_s == "projecto" ? "/" : "/#{key}"
  end

  # Cet utilisateur peut-il atteindre cette app ?
  def self.accessible?(key, user)
    k = key.to_s
    return false unless SHELLS.include?(k)
    return true if k == "projecto" # Membership suffit (ISC-203/230)
    return !!user if READ_OPEN_SHELLS.include?(k) # planto, builder : lecture ouverte
    return !!user&.superadmin? if SUPERADMIN_SHELLS.include?(k)
    !!user&.granted?(k) # InterfaceGrant (hub pour administratio/contacto/conceptio)
  end

  # Les apps visibles dans le switcher pour cet utilisateur (Projecto toujours inclus).
  # Les apps gelées n'y figurent pas, même accessibles.
  def self.accessible_for(user)
    (SHELLS - FROZEN_SHELLS).select { |k| accessible?(k, user) }
  end
end
