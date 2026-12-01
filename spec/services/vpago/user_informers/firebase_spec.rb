require 'spec_helper'

RSpec.describe Vpago::UserInformers::Firebase do
  describe '#document_reference_path' do
    let(:firestore_reference) { double(:firestore_reference, path: 'projects/central-market-internal/databases/(default)/documents/statuses/cart/2025-02-26/R851105933') }

    subject { described_class.new(nil) }

    it 'only return actual document path' do
      allow(subject).to receive(:firestore_reference).and_return(firestore_reference)
      expect(subject.document_reference_path).to eq("/statuses/cart/2025-02-26/R851105933")
    end
  end

  describe '#notify_step' do
    let(:order) { create(:order_with_line_items) }
    let(:firestore_reference) { double(:firestore_reference) }
    let(:steps_ref) { double(:steps_ref) }
    let(:step_doc_ref) { double(:step_doc_ref) }
    let(:now) { Time.current }

    subject { described_class.new(Vpago::PaymentAdapters::Order.for_order(order)) }

    before { allow(Time).to receive(:current).and_return(now) }

    it "writes the step's own document, leaving the order's document alone" do
      allow(subject).to receive(:firestore_reference).and_return(firestore_reference)
      expect(firestore_reference).to receive(:col).with('steps').and_return(steps_ref)
      expect(steps_ref).to receive(:doc).with('seats_assigning').and_return(step_doc_ref)
      expect(step_doc_ref).to receive(:set).with({ status: :done, updated_at: now })
      expect(firestore_reference).not_to receive(:set)

      subject.notify_step(:seats_assigning, status: :done)
    end
  end

  describe '#notify expected_steps' do
    let(:order) { create(:order_with_line_items) }
    let(:firestore_reference) { double(:firestore_reference, set: nil) }

    subject { described_class.new(Vpago::PaymentAdapters::Order.for_order(order)) }

    before do
      allow(subject).to receive(:firestore_reference).and_return(firestore_reference)
      allow(firestore_reference).to receive(:col).and_return(double(doc: double(set: nil)))
      allow(order).to receive(:pending_completion_steps).and_return([:seats_assigning])
    end

    it 'tells the page which completion steps to wait for once the order is complete' do
      order.update_columns(state: 'complete', completed_at: Time.current)

      subject.order_is_completed(processing: false)

      expect(firestore_reference).to have_received(:set).with(hash_including(expected_steps: [:seats_assigning]), merge: true)
    end

    it 'leaves them out before completion' do
      subject.order_is_processing(processing: true)

      expect(firestore_reference).to have_received(:set).with(hash_excluding(:expected_steps), merge: true)
    end
  end

  describe '#notify' do
    let(:order) { create(:order_with_line_items, state: :payment, payment_state: 'paid') }
    let(:now) { Time.current }
    let(:processing) { true }

    let(:firestore_reference) { double(:firestore_reference) }
    let(:histories_ref) { double(:histories_ref) }
    let(:history_doc_ref) { double(:history_doc_ref) }

    let(:data) do
      {
        processing: processing,
        message_code: :my_message_code,
        reason_code: :unable_to_connect_to_gateway,
        reason_message: 'This is reaason why error',
        order_state: order.state,
        payment_state: order.payment_state,
        completed: false,
        updated_at: now
      }
    end

    subject { described_class.new(Vpago::PaymentAdapters::Order.for_order(order)) }

    before do
      allow(Time).to receive(:current).and_return(now)
    end

    it 'reload order, set document with newly input data & add it history' do
      # reload order
      expect(order).to receive(:reload).and_call_original

      # set data to document with merge: true
      expect(subject).to receive(:firestore_reference).and_return(firestore_reference).twice
      expect(firestore_reference).to receive(:set).with(data, merge: true)

      # add data to histories collection with 'my_message_code' as ID
      expect(firestore_reference).to receive(:col).with('histories').and_return(histories_ref)
      expect(histories_ref).to receive(:doc).with(:my_message_code).and_return(history_doc_ref)
      expect(history_doc_ref).to receive(:set).with(data)

      subject.notify(:my_message_code, processing, :unable_to_connect_to_gateway, 'This is reaason why error')
    end
  end

  describe 'with a payment adapter' do
    let(:order) { create(:order_with_line_items) }
    let(:payment) { create(:payway_v2_payment, order: order, adapter_class: 'Vpago::SpecSupport::WorkAdapter') }
    let(:adapter) { payment.payment_adapter }
    let(:firestore_reference) { double(:firestore_reference, set: nil) }

    subject { adapter.user_informer }

    before do
      order.update_columns(state: 'complete', completed_at: Time.current)
      allow(subject).to receive(:firestore_reference).and_return(firestore_reference)
      allow(firestore_reference).to receive(:col).and_return(double(doc: double(set: nil)))
    end

    it "reports the adapter's work, not the already-complete order, as completed" do
      subject.payment_is_processing(processing: true)

      expect(firestore_reference).to have_received(:set).with(hash_including(order_state: 'complete', completed: false), merge: true)
      expect(firestore_reference).to have_received(:set).with(hash_excluding(:expected_steps), merge: true)
    end

    it 'reports completed once the work is done' do
      adapter.complete!

      subject.order_is_completed(processing: false)

      expect(firestore_reference).to have_received(:set).with(hash_including(completed: true, expected_steps: []), merge: true)
    end
  end

  describe '#firestore_reference with a payment adapter' do
    let(:payment) { create(:payway_v2_payment, adapter_class: 'Vpago::SpecSupport::WorkAdapter') }
    let(:firestore) { double(:firestore) }
    let(:cart_ref) { double(:cart_ref) }
    let(:date_ref) { double(:date_ref) }
    let(:document) { double(:document) }

    subject { payment.payment_adapter.user_informer }

    it "uses the payment's own document, so a status left on the order's can't read as this payment's" do
      allow(subject).to receive(:firestore).and_return(firestore)
      statuses_ref = double(:statuses_ref)
      expect(firestore).to receive(:col).with('statuses').and_return(statuses_ref)
      expect(statuses_ref).to receive(:doc).with('cart').and_return(cart_ref)
      expect(cart_ref).to receive(:col).with(payment.created_at.strftime('%Y-%m-%d')).and_return(date_ref)
      expect(date_ref).to receive(:doc).with(payment.number).and_return(document)

      expect(subject.firestore_reference).to be(document)
    end
  end
end
