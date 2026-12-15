import JavaScriptCore
import Testing
@testable import Vinyl33

@Suite struct ShuffleOrderWaitTests {
    @Test func readsTheListOnceTheStoreHasTheNewOrder() {
        var wait = ShuffleOrderWait()
        #expect(wait.readsList(at: 0))
        wait.didRead(at: 0)
        // Waiting on the store: only the occasional safety read.
        wait.note(.waiting, at: 0.1)
        #expect(wait.asksStore)
        #expect(!wait.readsList(at: 0.5))
        #expect(wait.readsList(at: 1.0))
        wait.didRead(at: 1.0)
        // In: read at once, every tick, and stop asking the store.
        wait.note(.answered, at: 1.3)
        #expect(wait.answeredAt == 1.3)
        #expect(!wait.asksStore)
        #expect(wait.readsList(at: 1.3))
        wait.didRead(at: 1.3)
        #expect(wait.readsList(at: 1.4))
    }

    @Test func readsMoreOftenWithNoStoreToWatch() {
        var wait = ShuffleOrderWait()
        wait.didRead(at: 0)
        wait.note(.unwatched, at: 0.1)
        #expect(!wait.asksStore)
        #expect(!wait.readsList(at: 0.3))
        #expect(wait.readsList(at: 0.4))
        #expect(wait.answeredAt == nil)
    }

    @Test func givesUpAtTheLimit() {
        let wait = ShuffleOrderWait()
        #expect(!wait.expired(at: ShuffleOrderWait.limit - 0.01))
        #expect(wait.expired(at: ShuffleOrderWait.limit))
    }
}

/// YTMusicJS.shuffleAnswered against a stand-in for YTM's queue store.
@Suite struct ShuffleAnsweredScriptTests {
    private func context() -> JSContext {
        let js = JSContext()!
        js.evaluateScript("""
        var window = this;
        var state = { queue: { items: [] } };
        var store = { dispatch: function () {}, getState: function () { return state; } };
        var document = { querySelector: function () { return { queue: { store: { store: store } } }; } };
        function song(id) { return { playlistPanelVideoRenderer: { videoId: id } }; }
        function wrapped(id) {
          return { playlistPanelVideoWrapperRenderer: { primaryRenderer: { playlistPanelVideoRenderer: { videoId: id } } } };
        }
        \(YTMusicJS.orderSignatureFunction)
        state.queue.items = [song('a'), wrapped('b'), song('c')];
        window.vinylShuffleWatch = { items: state.queue.items, order: vinylOrderSignature(state.queue.items) };
        """)
        return js
    }

    private func answer(_ js: JSContext) -> String? {
        js.evaluateScript(YTMusicJS.shuffleAnswered)?.toString()
    }

    @Test func signatureReadsBothItemShapes() {
        let js = context()
        #expect(js.evaluateScript("vinylOrderSignature(state.queue.items)")?.toString() == "a,b,c")
        #expect(js.evaluateScript("vinylOrderSignature([{ other: { videoId: 'z' } }])")?.toString() == "z")
    }

    @Test func answersOnlyWhenTheOrderChanges() {
        let js = context()
        #expect(answer(js) == "0")
        // New items, same order (e.g. a title filled in): still waiting.
        js.evaluateScript("state.queue.items = [song('a'), wrapped('b'), song('c')];")
        #expect(answer(js) == "0")
        js.evaluateScript("state.queue.items = [song('a'), song('c'), wrapped('b')];")
        #expect(answer(js) == "1")
        // Answered once; the watch is over.
        #expect(answer(js) == "")
    }

    @Test func nothingToWatchWithoutAPress() {
        let js = context()
        js.evaluateScript("window.vinylShuffleWatch = null;")
        #expect(answer(js) == "")
    }
}
