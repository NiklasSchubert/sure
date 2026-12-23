# Changes what a user may edit on an existing transfer besides its amounts.
# Permission checks are the caller's job.
class Transfer::Editor
  def initialize(transfer)
    @transfer = transfer
  end

  # Leaves out what +attributes+ does not name: confirming from the transaction
  # list sends only the status. Call it with the transfer row locked.
  def update_details!(attributes)
    update_category!(attributes[:category_id]) if attributes.key?(:category_id)
    transfer.update!(notes: attributes[:notes]) if attributes.key?(:notes)
  end

  def update_tags!(tag_ids)
    Transfer.transaction do
      [ transfer.outflow_transaction, transfer.inflow_transaction ].each do |transaction|
        transaction.tag_ids = tag_ids
        transaction.lock_attr!(:tag_ids)
      end
    end
  end

  private
    attr_reader :transfer

    # Reloaded under its row lock, so a cleanup clearing the category
    # meanwhile cannot leave an unchanged choice saved as a locked blank.
    # The lock marks it the user's choice, which syncs and the
    # stale-category cleanup leave alone, as they do a category set on the
    # transaction itself. Dropping the automatic categorizers' claim keeps
    # it the user's even where it is the value the AI or Bayes had set.
    def update_category!(category_id)
      outflow = transfer.outflow_transaction
      outflow.with_lock do
        outflow.update!(category_id: category_id)
        outflow.lock_attr!(:category_id)
        Transaction.drop_automatic_category_claims!([ outflow.id ])
      end
    end
end
