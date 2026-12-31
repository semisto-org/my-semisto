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
#    croit. `report` le rend sans rien écrire (`bin/rails users:noms:rapport`).
#
# Tout passe par du SQL brut et JAMAIS par le modèle `User` : `name` y est dans
# `ignored_columns` dès cette même PR, donc l'attribut n'existe plus côté Ruby.
# C'est aussi ce qu'on veut d'une migration — elle ne doit pas dépendre de la
# forme que le modèle aura dans six mois.
class UserNameBackfill
  Row = Struct.new(:id, :email, :former, :first_name, :name, :state, keyword_init: true)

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
  def self.report = new.report

  # Le rapport rendu en texte, une ligne par compte : c'est ce qu'on colle.
  def self.to_text(rows)
    return "(aucun compte)" if rows.empty?

    rows.map { |l|
      former = l.former.presence || "∅"
      "#{former.ljust(28)} → #{(l.first_name || '∅').ljust(16)} / #{(l.name || '∅').ljust(20)} [#{l.state}]"
    }.join("\n")
  end

  def perform!
    rows = report
    rows.each do |row|
      next unless row.state == "repris"
      connection.update(
        ActiveRecord::Base.sanitize_sql_array(
          [ "UPDATE users SET first_name = ?, last_name = ? WHERE id = ?", row.first_name, row.name, row.id ]
        ),
        "reprise-noms"
      )
    end
    rows
  end

  def report
    rows.map do |row|
      first_name, name = self.class.split(row["name"])
      already = row["first_name"].present? || row["last_name"].present?
      Row.new(
        id: row["id"], email: row["email_address"], former: row["name"],
        first_name: already ? row["first_name"] : first_name,
        name: already ? row["last_name"] : name,
        state: if already then "déjà posé (intact)"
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
