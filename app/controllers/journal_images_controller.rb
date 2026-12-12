class JournalImagesController < ApplicationController
  def show
    attachment = ActiveStorage::Attachment.find(params[:id])
    raise ActiveRecord::RecordNotFound unless attachment.record_type.in?(%w[JournalEntry JournalChartSnapshot])

    send_data attachment.blob.download, type: attachment.blob.content_type, disposition: "inline", filename: attachment.blob.filename.to_s
  end

  def destroy
    attachment = JournalEntry.find(params[:entry_id]).images_attachments.find(params[:id])
    journal = attachment.record.trading_journal
    attachment.purge
    redirect_to trading_journal_path(journal), notice: "첨부 이미지를 삭제했습니다."
  end
end
