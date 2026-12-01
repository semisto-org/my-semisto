# Issue #1063 (ISC-965) — un utilisateur porte désormais UN PRÉNOM et UN NOM.
#
# La colonne `name` n'est PAS supprimée ici, et c'est délibéré : elle est retirée
# du code (`User.ignored_columns`), plus lue ni écrite nulle part, mais elle
# reste en base avec sa valeur d'origine. Le retour arrière est alors trivial —
# on rebranche le code, la donnée est encore là — et le déploiement n'a rien à
# séquencer. Sa suppression est un geste ULTÉRIEUR, une fois Michael passé
# relire le découpage des vrais comptes à l'écran.
#
# La reprise vit dans `UserNameBackfill` plutôt qu'ici : la migration ne se
# rejoue pas, et Michael doit pouvoir relire ET rejouer le découpage
# (`bin/rails users:noms:rapport`, `users:noms:reprise`).
class AddFirstAndLastNameToUsers < ActiveRecord::Migration[8.1]
  def up
    # Nullables, comme `name` l'était : on ne rend rien obligatoire au passage —
    # un compte sans nom existe (invité qui n'a pas fini son inscription), et le
    # rendre invalide ferait échouer des chemins qui marchent aujourd'hui.
    add_column :users, :first_name, :string
    add_column :users, :last_name, :string

    say_with_time "reprise de `users.name` → prénom / nom" do
      lignes = UserNameBackfill.perform!
      lignes.each { |l| say "#{l.ancien.presence || '∅'} → #{l.prenom || '∅'} / #{l.nom || '∅'} [#{l.etat}]", true }
      lignes.count { |l| l.etat == "repris" }
    end
  end

  def down
    remove_column :users, :last_name
    remove_column :users, :first_name
  end
end
