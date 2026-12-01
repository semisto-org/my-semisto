class TodolistTemplateItem < ApplicationRecord
  belongs_to :todolist_template

  validates :title, presence: true

  # #811 — LA SYNTAXE DES DÉCALAGES, et pourquoi elle vit dans la ligne.
  #
  # Les tâches d'un modèle s'écrivent en bloc, une par ligne : c'est la forme
  # sous laquelle on a une checklist en tête, et la décision d'éviter un écran de
  # gestion ligne à ligne est écrite dans `HubSettings::TodolistTemplatesController`.
  # Poser le décalage dans la ligne le garde là où on écrit ; ouvrir un tableau à
  # deux colonnes pour ça, c'est renverser une décision au passage.
  #
  #   Commander les plants | J-7      → sept jours AVANT l'ancrage
  #   Planter              | J        → le jour de l'ancrage
  #   Arroser              | J+30     → trente jours après
  #   Ranger le matériel              → aucune échéance
  #
  # « J » est l'idiome de la maison (« rappel J-5 »), pas une invention : il se
  # lit sans mode d'emploi par quelqu'un qui organise des chantiers.
  #
  # On découpe sur le DERNIER `|` : un titre qui contient une barre verticale
  # reste intact tant que ce qui la suit n'est pas un décalage valide.
  SYNTAXE_DECALAGE = /\A[Jj]\s*([+-]\s*\d+)?\z/

  def self.parse_line(ligne)
    texte = ligne.to_s.strip
    return nil if texte.blank?

    avant, separateur, apres = texte.rpartition("|")
    return { title: texte, due_offset_days: nil } if separateur.empty?

    capture = SYNTAXE_DECALAGE.match(apres.strip)
    return { title: texte, due_offset_days: nil } unless capture && avant.strip.present?

    { title: avant.strip, due_offset_days: capture[1].to_s.delete(" ").to_i }
  end

  # L'inverse : ce que le champ de saisie doit ré-afficher. Sans lui, rouvrir un
  # modèle après l'avoir enregistré perdrait tous ses décalages à la sauvegarde
  # suivante — le bloc réécrit ce qu'il a lu.
  def to_line
    return title if due_offset_days.nil?

    "#{title} | J#{format('%+d', due_offset_days) unless due_offset_days.zero?}"
  end

  # L'échéance posée à l'instanciation. `nil` reste `nil` : un item sans décalage
  # donne une tâche sans échéance.
  def due_on_from(anchor)
    return nil if due_offset_days.nil?

    anchor + due_offset_days.days
  end
end
