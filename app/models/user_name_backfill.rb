# ISC-965 — la REPRISE de `users.name` vers `first_name` / `last_name`.
#
# Michael a saisi ces valeurs à la main, une par une (« Michael Brasseur »,
# « Marie-Claire Van den Berg », « Nova »). Le découpage est donc une LECTURE
# d'un champ humain, pas une conversion mécanique sûre : il doit se relire, se
# corriger à l'écran, et se rejouer sans rien casser. D'où trois propriétés que
# le code porte explicitement plutôt que de les promettre en commentaire :
#
# 1. **Le découpage est au PREMIER espace**, et le reste part dans le nom.
#    « Marie-Claire Van den Berg » → « Marie-Claire » / « Van den Berg ». Un nom
#    sans espace (« Nova », le compte IA) donne un prénom seul et un nom vide —
#    et Nova continue donc de s'appeler Nova partout.
# 2. **La reprise est IDEMPOTENTE** : elle ne touche qu'une ligne dont les deux
#    nouvelles colonnes sont vides. Rejouée, elle ne repasse jamais sur une
#    correction faite à la main depuis l'écran — c'est ce qui la rend rejouable
#    sans qu'on ait à se souvenir de ce qui a déjà été corrigé.
# 3. **Elle produit un RAPPORT** (ancien nom → prénom / nom, une ligne par
#    compte), parce qu'un découpage qu'on ne relit pas est un découpage qu'on
#    croit. `rapport` le rend sans rien écrire (`bin/rails users:noms:rapport`).
#
# Tout passe par du SQL brut et JAMAIS par le modèle `User` : `name` y est dans
# `ignored_columns` dès cette même PR, donc l'attribut n'existe plus côté Ruby.
# C'est aussi ce qu'on veut d'une migration — elle ne doit pas dépendre de la
# forme que le modèle aura dans six mois.
class UserNameBackfill
  Ligne = Struct.new(:id, :email, :ancien, :prenom, :nom, :etat, keyword_init: true)

  # Découpe « Prénom Nom » au premier espace. Rendu : [prénom, nom] — chacun
  # `nil` plutôt que `""` quand il manque, pour qu'une moitié absente soit
  # absente et pas vide (aucun espace orphelin ne peut alors se reformer).
  def self.split(full_name)
    raw = full_name.to_s.strip.squeeze(" ")
    return [ nil, nil ] if raw.blank?

    first_name, _, remainder = raw.partition(" ")
    [ first_name.presence, remainder.strip.presence ]
  end

  # Applique la reprise. Rend le rapport (un `Ligne` par compte examiné).
  def self.perform! = new.perform!

  # Le même rapport, SANS écrire — pour relire un découpage avant de le poser.
  def self.rapport = new.rapport

  # Le rapport rendu en texte, une ligne par compte : c'est ce qu'on colle.
  def self.to_text(rows)
    return "(aucun compte)" if rows.empty?

    rows.map { |l|
      former = l.ancien.presence || "∅"
      "#{former.ljust(28)} → #{(l.prenom || '∅').ljust(16)} / #{(l.nom || '∅').ljust(20)} [#{l.etat}]"
    }.join("\n")
  end

  def perform!
    rows = rapport
    rows.each do |row|
      next unless row.etat == "repris"
      connection.update(
        ActiveRecord::Base.sanitize_sql_array(
          [ "UPDATE users SET first_name = ?, last_name = ? WHERE id = ?", row.prenom, row.nom, row.id ]
        ),
        "reprise-noms"
      )
    end
    rows
  end

  def rapport
    rows.map do |row|
      first_name, name = self.class.split(row["name"])
      already = row["first_name"].present? || row["last_name"].present?
      Ligne.new(
        id: row["id"], email: row["email_address"], ancien: row["name"],
        prenom: already ? row["first_name"] : first_name,
        nom: already ? row["last_name"] : name,
        etat: if already then "déjà posé (intact)"
              elsif first_name.nil? then "sans nom (rien à reprendre)"
              else "repris"
              end
      )
    end
  end

  private

  def rows
    connection.select_all(
      "SELECT id, email_address, name, first_name, last_name FROM users ORDER BY id", "reprise-noms"
    ).to_a
  end

  def connection = ActiveRecord::Base.connection
end
