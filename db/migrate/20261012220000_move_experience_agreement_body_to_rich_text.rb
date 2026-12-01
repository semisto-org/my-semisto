# La convention Semisto Experience passe à l'éditeur riche (Michael, 2026-10-12) :
# une convention a des titres, des listes, du gras — la règle du 2026-07-07
# (« tout contenu libre s'édite dans l'éditeur riche ») ne l'avait pas encore
# rattrapée. Chaque version déjà publiée est transportée telle quelle : une ligne
# vide séparait deux paragraphes, elle en sépare toujours deux ; un simple retour
# à la ligne devient un saut de ligne. Puis la colonne texte disparaît, pour
# qu'aucun écrivain silencieux ne continue de la remplir.
class MoveExperienceAgreementBodyToRichText < ActiveRecord::Migration[8.1]
  def up
    return unless column_exists?(:experience_agreements, :body)

    select_rows("SELECT id, body, created_at, updated_at FROM experience_agreements WHERE body IS NOT NULL AND body <> ''").each do |id, body, created_at, updated_at|
      html = body.to_s.split(/\r?\n\s*\r?\n/).map(&:strip).reject(&:empty?)
                 .map { |para| "<p>#{ERB::Util.html_escape(para).gsub(/\r?\n/, '<br>')}</p>" }.join
      execute <<~SQL
        INSERT INTO action_text_rich_texts (name, body, record_type, record_id, created_at, updated_at)
        VALUES ('body', #{quote(html)}, 'ExperienceAgreement', #{quote(id)}, #{quote(created_at)}, #{quote(updated_at)})
        ON CONFLICT (record_type, record_id, name) DO NOTHING
      SQL
    end
    remove_column :experience_agreements, :body
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def quote(value) = connection.quote(value)
end
