import Foundation
import Testing

@testable import Tinycast

extension AISuite.AIChatTests {
    @Test(.timeLimit(.minutes(1))) func agentWorkspacesPersistWithTheirChat() throws {
        let scratch = try ChatScratch()
        let store = scratch.store
        let directory = scratch.directory.url
        let folder = URL(fileURLWithPath: "/Users/reader/project")
        let chat = AIChatState(history: store)
        chat.setAgent(AgentWorkspace(folder: folder, mode: .autoEdit))
        chat.send("Tidy the folder", using: ScriptedProvider(rounds: []))
        chat.setAgentThread(AgentThread(route: "claude", folder: folder.path, id: "s1"))
        let reopened = ChatHistoryStore(directory: directory)
        let loaded = reopened.session(id: chat.session.id)
        expect(loaded?.agent == AgentWorkspace(folder: folder, mode: .autoEdit),
            "a chat reopens in its folder and mode")
        expect(loaded?.agentThread?.id == "s1", "and continues the CLI's own session")
        expect(reopened.recentAgentFolders(limit: 6) == [folder], "the folder is offered again")

        chat.setAgent(AgentWorkspace(folder: URL(fileURLWithPath: "/Users/reader/other"), mode: .ask))
        expect(chat.session.agentThread == nil, "a new folder leaves the old session behind")
        expect(ChatHistoryStore(directory: directory).session(id: chat.session.id)?.agentThread == nil,
            "on disk too")
        chat.setAgent(nil)
        expect(ChatHistoryStore(directory: directory).session(id: chat.session.id)?.agent == nil,
            "no folder is a chat again")

        var session = ChatSession()
        session.append(ChatMessage(role: .user, text: "go"))
        session.append(
            ChatMessage(
                role: .assistant, text: "done", state: .complete,
                toolUses: [
                    ChatToolUse(
                        callID: "c1", origin: "", title: "a.txt", state: .completed, textOffset: 0,
                        sequence: 0, kind: .read),
                    ChatToolUse(
                        callID: "c2", origin: "Files", title: "write", state: .completed, textOffset: 0,
                        sequence: 1)
                ]))
        store.save(session)
        let kinds = ChatHistoryStore(directory: directory).session(id: session.id)?.messages[1].toolUses
            .map(\.kind)
        expect(kinds == [.read, nil], "an agent's step keeps its kind, a server's call keeps none")
    }

    @Test(.timeLimit(.minutes(1))) func approvalsWaitInLineAndGrantsClearTheQueue() async throws {
        let scratch = try ChatScratch()
        let store = scratch.store
        let chat = AIChatState(history: store)
        chat.setAgent(AgentWorkspace(folder: URL(fileURLWithPath: "/Users/reader/project"), mode: .ask))
        let tests = AgentApprovalRequest(id: "1", action: .command("npm test"))
        let again = AgentApprovalRequest(id: "2", action: .command("npm test"))
        let clean = AgentApprovalRequest(id: "3", action: .command("rm -rf build"))
        let first = Task { await chat.requestApproval(tests) }
        let second = Task { await chat.requestApproval(again) }
        let third = Task { await chat.requestApproval(clean) }
        for _ in 0..<50 where chat.approvalPosition.count < 3 { await Task.yield() }
        expect(chat.pendingApproval == tests, "the first question is shown first")
        expect(chat.approvalPosition == (0, 3), "as the first of three")

        chat.answerApproval(.allowForChat)
        expect(chat.pendingApproval == clean, "a grant answers what it covers that was waiting")
        expect(chat.approvalPosition == (2, 3), "and the count moves past it")
        chat.answerApproval(.deny)
        expect(chat.pendingApproval == nil && chat.approvalPosition == (0, 0), "an empty queue shows nothing")
        let answers = [await first.value, await second.value, await third.value]
        expect(answers == [.allowForChat, .allow, .deny],
            "the first allowed for the chat, its repeat on that grant, the other command refused")

        let late = Task { await chat.requestApproval(clean) }
        for _ in 0..<50 where chat.pendingApproval == nil { await Task.yield() }
        chat.cancel()
        let refused = await late.value
        expect(refused == .deny, "stopping the reply refuses what it was waiting on")
        expect(chat.pendingApproval == nil, "and leaves no card behind")
    }

    @Test(.timeLimit(.minutes(1))) func refusedStepsSayTheyNeverRan() async throws {
        let scratch = try ChatScratch()
        let store = scratch.store
        let directory = scratch.directory.url
        let chat = AIChatState(history: store)
        chat.setAgent(AgentWorkspace(folder: URL(fileURLWithPath: "/Users/reader/project"), mode: .ask))
        let provider = HeldProvider(opening: [.toolCall(id: "c1", origin: "", title: "rm -rf build", kind: .command)])
        chat.send("Clean up", using: provider)
        for _ in 0..<50 where chat.session.messages.last?.toolUses.isEmpty != false {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let question = Task {
            await chat.requestApproval(AgentApprovalRequest(id: "c1", action: .command("rm -rf build")))
        }
        for _ in 0..<50 where chat.pendingApproval == nil { await Task.yield() }
        chat.answerApproval(.deny)
        _ = await question.value
        expect(chat.session.messages.last?.toolUses.first?.state == .declined,
            "a refused step is marked as never run the moment it is refused")
        provider.send(.toolResult(id: "c1", isError: true))
        provider.finish()
        await Self.settled(chat)
        expect(chat.session.messages.last?.toolUses.first?.state == .declined,
            "the error the CLI reports for it does not turn it into a failure")
        let reloaded = ChatHistoryStore(directory: directory).session(id: chat.session.id)
        expect(reloaded?.messages.last?.toolUses.first?.state == .declined, "and it stays refused on disk")

        let read = ChatToolUse(
            callID: "a", origin: "", title: "a.txt", state: .completed, textOffset: 0, sequence: 0, kind: .read)
        let refused = ChatToolUse(
            callID: "b", origin: "", title: "rm", state: .declined, textOffset: 0, sequence: 1, kind: .command)
        expect(refused.label == "Didn't run rm", "a refused command says it did not run")
        expect(refused.awaitingLabel == "Waiting to run rm", "a step under its card says it waits")
        expect([read, refused].completedLabel == "Read 1 file · 1 not allowed",
            "a run counts what ran by kind, then what was refused")
        expect([refused].completedLabel == "1 not allowed", "a run of refusals is only that")
        expect([read, refused].failedCount == 0, "a refusal is not a failure")
    }

    @Test(.timeLimit(.minutes(1))) func waitingChatsPutTheOpenOneFirst() async throws {
        let scratch = try ChatScratch()
        let store = scratch.store
        let chats = AIChatSurfacesState(history: store)
        let workspace = AgentWorkspace(folder: URL(fileURLWithPath: "/Users/reader/project"), mode: .ask)
        let parked = chats.window
        parked.setAgent(workspace)
        parked.send("Tidy up", using: HeldProvider(opening: []))
        let first = Task {
            await parked.requestApproval(AgentApprovalRequest(id: "1", action: .command("ls")))
        }
        for _ in 0..<50 where parked.pendingApproval == nil { await Task.yield() }
        expect(chats.waiting.map(\.session.id) == [parked.session.id], "a question makes its chat wait")

        chats.newWindowChat()
        let open = chats.window
        open.setAgent(workspace)
        open.send("Build it", using: HeldProvider(opening: []))
        let second = Task {
            await open.requestApproval(AgentApprovalRequest(id: "2", action: .command("make")))
        }
        for _ in 0..<50 where open.pendingApproval == nil { await Task.yield() }
        expect(
            chats.waiting.map(\.session.id) == [open.session.id, parked.session.id],
            "the open chat leads, and one moved aside still waits behind it")

        parked.answerApproval(.deny)
        open.cancel()
        _ = await (first.value, second.value)
        expect(chats.waiting.isEmpty, "an answer or a stop ends the wait")
        parked.cancel()
    }

    @Test(.timeLimit(.minutes(1))) func stepsKeepWhatTheyPrintedOnDisk() async throws {
        let scratch = try ChatScratch()
        let store = scratch.store
        let directory = scratch.directory.url
        let chat = AIChatState(history: store)
        let provider = HeldProvider(opening: [
            .toolCall(
                id: "c1", origin: "", title: "ls nope", kind: .command,
                detail: ChatToolDetail(input: "ls nope", explanation: "列出一个不存在的目录"))
        ])
        chat.send("List it", using: provider)
        expect(chat.replyStartedAt != nil, "a reply in flight knows when it began")
        for _ in 0..<50 where chat.session.messages.last?.toolUses.isEmpty != false {
            try? await Task.sleep(for: .milliseconds(10))
        }
        provider.send(.toolResult(id: "c1", isError: true, output: "ls: nope: No such file", exitCode: 1))
        provider.finish()
        await Self.settled(chat)
        expect(chat.replyStartedAt == nil, "and forgets once it has ended")
        let use = chat.session.messages.last?.toolUses.first
        expect(use?.detail?.output == "ls: nope: No such file" && use?.detail?.exitCode == 1,
            "a step's result lands on its row")
        expect(use?.label == "Ran ls nope · exit code 1", "a command that exited non-zero says with what")
        let reloaded = ChatHistoryStore(directory: directory).session(id: chat.session.id)
        expect(reloaded?.messages.last?.toolUses.first?.detail == use?.detail,
            "the whole command, its sentence, output and exit code are kept on disk")
        let unknown = ChatToolUse(
            callID: "x", origin: "", title: "ls", state: .failed, textOffset: 0, sequence: 0, kind: .command)
        expect(unknown.label == "Couldn't run ls", "a failure with no exit code does not claim it ran")
        let read = ChatToolUse(
            callID: "y", origin: "", title: "a.txt", state: .failed, textOffset: 0, sequence: 1, kind: .read)
        expect(read.label == "Couldn't read a.txt", "nor does a read that failed")
    }

    private func expect(_ result: Bool, _ message: String, sourceLocation: SourceLocation = #_sourceLocation) {
        if !result { Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation) }
    }
}

final class HeldProvider: AIProvider, @unchecked Sendable {
    private let lock = NSLock()
    private let opening: [AIStreamEvent]
    private var continuation: AIProviderStream.Continuation?

    init(opening: [AIStreamEvent]) {
        self.opening = opening
    }

    func stream(_ request: AIRequest) -> AIProviderStream {
        AIProviderStream { continuation in
            for event in opening { continuation.yield(event) }
            lock.withLock { self.continuation = continuation }
        }
    }

    func send(_ event: AIStreamEvent) {
        lock.withLock { continuation }?.yield(event)
    }

    func finish() {
        let continuation = lock.withLock { self.continuation }
        continuation?.yield(.finished)
        continuation?.finish()
    }
}
