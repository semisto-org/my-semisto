class AddLastSeenAtToUsers < ActiveRecord::Migration[8.1]
  # Présence « vu en ligne » des utilisateurs de l'app INTERNE (pas le portail
  # My Semisto, qui a son propre sujet Member). Écrit de façon throttlée par
  # ApplicationController (au plus une fois toutes les 5 min). Pas d'index : on
  # ne trie pas par cette colonne (l'écran Personnes trie par nom).
  def change
    add_column :users, :last_seen_at, :datetime
  end
end
