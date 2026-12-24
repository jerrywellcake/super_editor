import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';

import '../../test_tools_user_input.dart';
import '../supereditor_test_tools.dart';

Future<void> main() async {
  // Replace the default test binding with our fake so we can override the
  // keyboard modifier state.
  //
  // This affects all the tests in this file, and can't be reset, so only tests
  // that use this binding are in this test file.
  final FakeServicesBinding fakeServicesBinding = FakeServicesBinding();

  group('text.dart', () {
    group('ToggleTextAttributionsCommand', () {
      test('it toggles selected text and nothing more', () {
        final document = MutableDocument(
          nodes: [
            ParagraphNode(
              id: 'paragraph',
              text: AttributedText(' make me bold '),
            )
          ],
        );
        final composer = MutableDocumentComposer();
        final editor = createDefaultDocumentEditor(document: document, composer: composer);

        final request = ToggleTextAttributionsRequest(
          documentRange: const DocumentSelection(
            base: DocumentPosition(
              nodeId: 'paragraph',
              nodePosition: TextNodePosition(offset: 1),
            ),
            extent: DocumentPosition(
              nodeId: 'paragraph',
              // IMPORTANT: we want to end the bold at the 'd' character but
              // the TextPosition indexes the ' ' after the 'd'. This is because
              // TextPosition references the character after the selection, not
              // the last character in the selection. See the TextPosition class
              // definition for more information.
              nodePosition: TextNodePosition(offset: 13),
            ),
          ),
          attributions: {boldAttribution},
        );

        editor.execute([request]);

        final boldedText = (document.first as ParagraphNode).text;
        expect(boldedText.getAllAttributionsAt(0), <dynamic>{});
        expect(boldedText.getAllAttributionsAt(1), {boldAttribution});
        expect(boldedText.getAllAttributionsAt(12), {boldAttribution});
        expect(boldedText.getAllAttributionsAt(13), <dynamic>{});
      });

      test('it keeps the spans of a node that already has the attribution', () {
        final (document, editor) = _createTwoParagraphEditor();
        editor.execute([
          AddTextAttributionsRequest(
            documentRange: _selectAcrossParagraphs(0, 12),
            attributions: {boldAttribution},
          ),
          RemoveTextAttributionsRequest(
            documentRange: (document.first as TextNode).rangeBetween(0, 12),
            attributions: {boldAttribution},
          ),
        ]);

        // The first paragraph isn't bold, so this bolds the selection. The selected part
        // of the second paragraph already is.
        editor.execute([
          ToggleTextAttributionsRequest(
            documentRange: _selectAcrossParagraphs(6, 5),
            attributions: {boldAttribution},
          ),
        ]);

        expect(_markersOf(document, 'one'), [(boldAttribution, 6, true), (boldAttribution, 11, false)]);
        expect(_markersOf(document, 'two'), [(boldAttribution, 0, true), (boldAttribution, 11, false)]);
      });
    });

    group('AddTextAttributionsCommand', () {
      test('it can replace a font size that was applied twice to the same text', () {
        final (document, editor) = _createTwoParagraphEditor();

        void setFontSize(double fontSize, int startInFirst, int endInSecond) {
          editor.execute([
            AddTextAttributionsRequest(
              documentRange: _selectAcrossParagraphs(startInFirst, endInSecond),
              attributions: {FontSizeAttribution(fontSize)},
            ),
          ]);
        }

        setFontSize(12, 0, 12);
        setFontSize(12, 6, 5);
        setFontSize(16, 0, 12);

        for (final nodeId in ['one', 'two']) {
          expect(_markersOf(document, nodeId), [
            (const FontSizeAttribution(16), 0, true),
            (const FontSizeAttribution(16), 11, false),
          ]);
        }
      });

      test('it ignores the end of a selection that has no text', () {
        final (document, editor) = _createTwoParagraphEditor();

        editor.execute([
          AddTextAttributionsRequest(
            documentRange: _selectAcrossParagraphs(6, 0),
            attributions: {boldAttribution},
          ),
        ]);

        expect(_markersOf(document, 'one'), [(boldAttribution, 6, true), (boldAttribution, 11, false)]);
        expect(_markersOf(document, 'two'), isEmpty);
      });
    });

    group('TextComposable text entry', () {
      test('it does nothing when meta is pressed', () {
        // Make sure we're using our fake binding so we can override keyboard
        // modifier state.
        assert(ServicesBinding.instance == fakeServicesBinding);

        // Activate the fake binding.
        fakeServicesBinding.activate();
        // Ensure we deactivate the fake binding when we're done.
        addTearDown(() => fakeServicesBinding.deactivate());

        final editContext = _createEditContext();

        // Press just the meta key.
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.meta,
            physicalKey: PhysicalKeyboardKey.metaLeft,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);

        // Press "a" + meta key
        fakeServicesBinding.fakeKeyboard.isMetaPressed = true;
        expect(HardwareKeyboard.instance.isMetaPressed, isTrue);
        result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        fakeServicesBinding.fakeKeyboard.isMetaPressed = false;
        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);
      });

      test('it does nothing when nothing is selected', () async {
        final editContext = _createEditContext();

        // Try to type a character.
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);
      });

      test('it does nothing when the selection is not collapsed', () {
        final editContext = _createEditContext();

        // Add a paragraph to the document.
        (editContext.document as MutableDocument).add(
          ParagraphNode(
            id: 'paragraph',
            text: AttributedText('This is some text'),
          ),
        );

        // Select multiple characters in the paragraph
        editContext.editor.execute([
          const ChangeSelectionRequest(
            DocumentSelection(
              base: DocumentPosition(
                nodeId: 'paragraph',
                nodePosition: TextNodePosition(offset: 0),
              ),
              extent: DocumentPosition(
                nodeId: 'paragraph',
                nodePosition: TextNodePosition(offset: 1),
              ),
            ),
            SelectionChangeType.expandSelection,
            SelectionReason.userInteraction,
          ),
        ]);

        // Try to type a character.
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);
      });

      test('it does nothing when a non-text node is selected', () {
        final editContext = _createEditContext();

        // Add a non-text node to the document.
        (editContext.document as MutableDocument).add(
          HorizontalRuleNode(id: 'horizontal_rule'),
        );

        // Select the horizontal rule node.
        editContext.editor.execute([
          const ChangeSelectionRequest(
            DocumentSelection.collapsed(
              position: DocumentPosition(
                nodeId: 'horizontal_rule',
                nodePosition: UpstreamDownstreamNodePosition.downstream(),
              ),
            ),
            SelectionChangeType.placeCaret,
            SelectionReason.userInteraction,
          ),
        ]);

        // Try to type a character.
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);
      });

      testWidgets('it does nothing when the key doesn\'t have a character', (WidgetTester tester) async {
        final editContext = _createEditContext();

        // Add a paragraph to the document.
        (editContext.document as MutableDocument).add(
          ParagraphNode(
            id: 'paragraph',
            text: AttributedText('This is some text'),
          ),
        );

        // Select multiple characters in the paragraph
        editContext.editor.execute([
          const ChangeSelectionRequest(
            DocumentSelection.collapsed(
              position: DocumentPosition(
                nodeId: 'paragraph',
                nodePosition: TextNodePosition(offset: 0),
              ),
            ),
            SelectionChangeType.placeCaret,
            SelectionReason.userInteraction,
          ),
        ]);

        // Press the "alt" key
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            character: null,
            logicalKey: LogicalKeyboardKey.alt,
            physicalKey: PhysicalKeyboardKey.altLeft,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);

        // Press the "enter" key
        result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            character: '', // Empirically, pressing enter sends '' as the character instead of null
            logicalKey: LogicalKeyboardKey.enter,
            physicalKey: PhysicalKeyboardKey.enter,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should pass on handling the key.
        expect(result, ExecutionInstruction.continueExecution);
      });

      test('it inserts an English character', () {
        final editContext = _createEditContext();

        // Add a paragraph to the document.
        (editContext.document as MutableDocument).add(
          ParagraphNode(
            id: 'paragraph',
            text: AttributedText('This is some text'),
          ),
        );

        // Select multiple characters in the paragraph
        editContext.editor.execute([
          const ChangeSelectionRequest(
            DocumentSelection.collapsed(
              position: DocumentPosition(
                nodeId: 'paragraph',
                nodePosition: TextNodePosition(offset: 0),
              ),
            ),
            SelectionChangeType.placeCaret,
            SelectionReason.userInteraction,
          ),
        ]);

        // Press the "a" key
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            character: 'a',
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should insert a character
        expect(result, ExecutionInstruction.haltExecution);
        expect(
          (editContext.document.first as TextNode).text.toPlainText(),
          'aThis is some text',
        );
      });

      testWidgets('it inserts a non-English character', (WidgetTester tester) async {
        final editContext = _createEditContext();

        // Add a paragraph to the document.
        (editContext.document as MutableDocument).add(
          ParagraphNode(
            id: 'paragraph',
            text: AttributedText('This is some text'),
          ),
        );

        // Select multiple characters in the paragraph
        editContext.editor.execute([
          const ChangeSelectionRequest(
            DocumentSelection.collapsed(
              position: DocumentPosition(
                nodeId: 'paragraph',
                nodePosition: TextNodePosition(offset: 0),
              ),
            ),
            SelectionChangeType.placeCaret,
            SelectionReason.userInteraction,
          ),
        ]);

        // Type a non-English character
        var result = anyCharacterToInsertInTextContent(
          editContext: editContext,
          keyEvent: const KeyDownEvent(
            character: 'ß',
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
          ),
        );

        // The handler should insert a character
        expect(result, ExecutionInstruction.haltExecution);
        expect(
          (editContext.document.first as TextNode).text.toPlainText(),
          'ßThis is some text',
        );
      });
    });

    group('TextNode', () {
      group('computeSelection', () {
        test('throws if passed other types of NodePosition', () {
          final node = TextNode(
            id: 'text node',
            text: AttributedText('text'),
          );
          expect(
            () => node.computeSelection(
              base: const UpstreamDownstreamNodePosition.upstream(),
              extent: const UpstreamDownstreamNodePosition.downstream(),
            ),
            throwsAssertionError,
          );
        });

        test('preserves the affinity of extent', () {
          final node = TextNode(
            id: 'text node',
            text: AttributedText('text'),
          );

          final selectionWithUpstream = node.computeSelection(
            base: const TextNodePosition(
              offset: 0,
              affinity: TextAffinity.downstream,
            ),
            extent: const TextNodePosition(
              offset: 3,
              affinity: TextAffinity.upstream,
            ),
          );
          expect(selectionWithUpstream.affinity, TextAffinity.upstream);

          final selectionWithDownstream = node.computeSelection(
            base: const TextNodePosition(
              offset: 0,
              affinity: TextAffinity.upstream,
            ),
            extent: const TextNodePosition(
              offset: 3,
              affinity: TextAffinity.downstream,
            ),
          );
          expect(selectionWithDownstream.affinity, TextAffinity.downstream);
        });
      });
    });

    group('TextNodeSelection', () {
      group('get base', () {
        test('preserves affinity', () {
          const selectionWithUpstream = TextNodeSelection.collapsed(offset: 0, affinity: TextAffinity.upstream);
          expect(selectionWithUpstream.base.affinity, TextAffinity.upstream);

          const selectionWithDownstream = TextNodeSelection.collapsed(offset: 0, affinity: TextAffinity.downstream);
          expect(selectionWithDownstream.base.affinity, TextAffinity.downstream);
        });
      });

      group('get extent', () {
        test('preserves affinity', () {
          const selectionWithUpstream = TextNodeSelection.collapsed(offset: 0, affinity: TextAffinity.upstream);
          expect(selectionWithUpstream.extent.affinity, TextAffinity.upstream);

          const selectionWithDownstream = TextNodeSelection.collapsed(offset: 0, affinity: TextAffinity.downstream);
          expect(selectionWithDownstream.extent.affinity, TextAffinity.downstream);
        });
      });
    });
  });
}

SuperEditorContext _createEditContext() {
  final document = MutableDocument();
  final composer = MutableDocumentComposer();
  final documentEditor = createDefaultDocumentEditor(document: document, composer: composer);
  final fakeLayout = FakeDocumentLayout();
  return SuperEditorContext(
    editorFocusNode: FocusNode(),
    editor: documentEditor,
    document: document,
    getDocumentLayout: () => fakeLayout,
    composer: composer,
    scroller: FakeSuperEditorScroller(),
    commonOps: CommonEditorOperations(
      editor: documentEditor,
      document: document,
      composer: composer,
      documentLayoutResolver: () => fakeLayout,
    ),
  );
}

(MutableDocument, Editor) _createTwoParagraphEditor() {
  final document = MutableDocument(
    nodes: [
      ParagraphNode(id: 'one', text: AttributedText('First things')),
      ParagraphNode(id: 'two', text: AttributedText('Other things')),
    ],
  );
  return (document, createDefaultDocumentEditor(document: document, composer: MutableDocumentComposer()));
}

DocumentSelection _selectAcrossParagraphs(int startInFirst, int endInSecond) {
  return DocumentSelection(
    base: DocumentPosition(nodeId: 'one', nodePosition: TextNodePosition(offset: startInFirst)),
    extent: DocumentPosition(nodeId: 'two', nodePosition: TextNodePosition(offset: endInSecond)),
  );
}

List<(Attribution, int, bool)> _markersOf(Document document, String nodeId) {
  final text = (document.getNodeById(nodeId) as TextNode).text;
  return [
    for (final marker in text.spans.markers) (marker.attribution, marker.offset, marker.isStart),
  ];
}
