module MailNova
  # The texts the team reuses in a mailbox: Nova may draw on them.
  module Templates
    MAX = 30
    EXCERPT = 1_500

    module_function

    def of(mailbox)
      rows = mailbox.templates.by_name.limit(MAX).to_a
      return if rows.empty?

      "Réponses types de cette boîte. Si l'une convient, pars d'elle, garde ses informations et remplace #{MailTemplate::FIRST_NAME} par le prénom de la personne :\n" +
        rows.map { |t| "<template nom=\"#{Reading.plain(t.name).tr('"', "'")}\">\n#{Reading.plain(t.body).truncate(EXCERPT)}\n</template>" }.join("\n")
    end
  end
end
