import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../subberry_theme.dart';
import 'support_repository.dart';

MaterialPageRoute<T> supportPageRoute<T>(BuildContext context, Widget page) {
  final base = Theme.of(context);
  final theme = subberryTheme(
    base.copyWith(
      colorScheme: ColorScheme.fromSeed(seedColor: SubberryPalette.lavender)
          .copyWith(error: base.colorScheme.error),
    ),
  );
  return MaterialPageRoute<T>(
    builder: (_) => Theme(
      data: theme.copyWith(
        listTileTheme: theme.listTileTheme.copyWith(
          iconColor: SubberryPalette.navy,
        ),
      ),
      child: page,
    ),
  );
}

Future<void> openSupportPage(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(supportPageRoute<void>(context, page));

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error is FirebaseFunctionsException &&
                (error.message?.isNotEmpty ?? false)
            ? error.message!
            : 'Could not save your query. Please try again.',
      ),
    ),
  );
}

class SupportInboxScreen extends StatefulWidget {
  const SupportInboxScreen({
    super.key,
    required this.repository,
    required this.uid,
    this.inbox = SupportInbox.mine,
    this.businessId,
    this.onChooseBusiness,
    this.supportWebsite,
  });

  final SupportRepository repository;
  final String uid;
  final SupportInbox inbox;
  final String? businessId;
  final VoidCallback? onChooseBusiness;
  final Uri? supportWebsite;

  @override
  State<SupportInboxScreen> createState() => _SupportInboxScreenState();
}

class _SupportInboxScreenState extends State<SupportInboxScreen> {
  int _pageSize = 30;
  late Stream<SupportPage> _stream = _watch();

  Stream<SupportPage> _watch() => widget.repository.watchInbox(
    widget.inbox,
    widget.businessId ?? widget.uid,
    _pageSize,
  );

  Future<void> _openWebsite(Uri website) async {
    try {
      if (await launchUrl(website, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // Use the same feedback if the device rejects the link.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The support website is unavailable.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.inbox == SupportInbox.mine;
    final title = switch (widget.inbox) {
      SupportInbox.mine => 'Help & Support',
      SupportInbox.business => 'Customer Queries',
      SupportInbox.support => 'Support Inbox',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: StreamBuilder<SupportPage>(
          stream: _stream,
          builder: (context, snapshot) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (mine) ...[
                ListTile(
                  leading: const Icon(Icons.support_agent_outlined),
                  title: const Text('Contact Subberry'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSupportPage(
                    context,
                    SupportComposeScreen(
                      repository: widget.repository,
                      uid: widget.uid,
                    ),
                  ),
                ),
                if (widget.onChooseBusiness != null)
                  ListTile(
                    leading: const Icon(Icons.storefront_outlined),
                    title: const Text('Ask a Business'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: widget.onChooseBusiness,
                  ),
                if (widget.supportWebsite case final website?)
                  ListTile(
                    leading: const Icon(Icons.open_in_new),
                    title: const Text('Support website'),
                    onTap: () => _openWebsite(website),
                  ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'My Queries',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
              if (snapshot.hasError)
                _Retry(
                  message: 'Could not load queries.',
                  retry: () => setState(() {
                    _stream = _watch();
                  }),
                )
              else if (!snapshot.hasData)
                const Center(child: CircularProgressIndicator())
              else if (snapshot.requireData.docs.isEmpty)
                const ListTile(title: Text('No queries yet.'))
              else ...[
                for (final doc in snapshot.requireData.docs)
                  _ticketTile(doc, mine),
                if (snapshot.requireData.docs.length == _pageSize)
                  TextButton(
                    onPressed: () => setState(() {
                      _pageSize += 30;
                      _stream = _watch();
                    }),
                    child: const Text('Load more'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _ticketTile(SupportDocument doc, bool mine) {
    final ticket = doc.data()!;
    final unread =
        ticket['revision'] != ticket[mine ? 'openerRead' : 'recipientRead'];
    final party = mine ? ticket['recipientName'] : ticket['openerName'];
    final status = ticket['status'] == 'resolved' ? 'Resolved' : 'Open';
    return ListTile(
      leading: Badge(
        isLabelVisible: unread,
        backgroundColor: SubberryPalette.navy,
        child: const Icon(Icons.forum_outlined),
      ),
      tileColor: unread ? SubberryPalette.lavenderTint : null,
      title: Text(ticket['subject'] as String),
      subtitle: Text('$party · $status${unread ? ' · Unread' : ''}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openSupportPage(
        context,
        SupportThreadScreen(
          repository: widget.repository,
          uid: widget.uid,
          ticketId: doc.id,
        ),
      ),
    );
  }
}

class SupportComposeScreen extends StatefulWidget {
  const SupportComposeScreen({
    super.key,
    required this.repository,
    required this.uid,
    this.businessId,
    this.businessName,
  });

  final SupportRepository repository;
  final String uid;
  final String? businessId;
  final String? businessName;

  @override
  State<SupportComposeScreen> createState() => _SupportComposeScreenState();
}

class _SupportComposeScreenState extends State<SupportComposeScreen> {
  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _body = TextEditingController();
  late final _requestId = widget.repository.newRequestId();
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !_form.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      await widget.repository.create(
        _requestId,
        _subject.text.trim(),
        _body.text.trim(),
        widget.businessId,
      );
      if (!mounted) return;
      unawaited(
        Navigator.of(context).pushReplacement<void, void>(
          supportPageRoute<void>(
            context,
            SupportThreadScreen(
              repository: widget.repository,
              uid: widget.uid,
              ticketId: _requestId,
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        _showError(context, error);
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: Scaffold(
      appBar: AppBar(title: const Text('New Query')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('To ${widget.businessName ?? 'Subberry Support'}'),
              const SizedBox(height: 16),
              TextFormField(
                controller: _subject,
                enabled: !_sending,
                maxLength: 120,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Subject'),
                validator: (value) =>
                    value!.trim().isEmpty ? 'Enter a subject.' : null,
              ),
              TextFormField(
                controller: _body,
                enabled: !_sending,
                maxLength: 2000,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(labelText: 'Message'),
                validator: (value) =>
                    value!.trim().isEmpty ? 'Enter a message.' : null,
              ),
              FilledButton(
                onPressed: _sending ? null : _send,
                child: Text(_sending ? 'Sending…' : 'Send query'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class SupportThreadScreen extends StatefulWidget {
  const SupportThreadScreen({
    super.key,
    required this.repository,
    required this.uid,
    required this.ticketId,
  });

  final SupportRepository repository;
  final String uid;
  final String ticketId;

  @override
  State<SupportThreadScreen> createState() => _SupportThreadScreenState();
}

class _SupportThreadScreenState extends State<SupportThreadScreen> {
  final _reply = TextEditingController();
  int _pageSize = 40;
  int _readRequested = 0;
  String? _replyId;
  bool _busy = false;
  late Stream<SupportDocument> _ticket = widget.repository.watchTicket(
    widget.ticketId,
  );
  late Stream<SupportPage> _messages = _watchMessages();

  Stream<SupportPage> _watchMessages() =>
      widget.repository.watchMessages(widget.ticketId, _pageSize);

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  void _markRead(int revision, int read) {
    if (revision <= read || revision <= _readRequested) return;
    _readRequested = revision;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) {
        if (_readRequested == revision) _readRequested = 0;
        return;
      }
      try {
        await widget.repository.update(
          widget.ticketId,
          'read',
          revision: revision,
        );
      } catch (_) {
        if (_readRequested == revision) _readRequested = 0;
      }
    });
  }

  Future<void> _update(String action) async {
    if (_busy) return;
    final body = _reply.text.trim();
    if (action == 'reply' && body.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.repository.update(
        widget.ticketId,
        action,
        messageId: action == 'reply'
            ? _replyId ??= widget.repository.newRequestId()
            : null,
        body: action == 'reply' ? body : null,
      );
      if (mounted && action == 'reply') {
        _reply.clear();
        _replyId = null;
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<SupportDocument>(
    stream: _ticket,
    builder: (context, snapshot) {
      final ticket = snapshot.data?.data();
      final resolved = ticket?['status'] == 'resolved';
      return Scaffold(
        appBar: AppBar(title: Text(ticket?['subject'] as String? ?? 'Query')),
        body: SafeArea(
          child: snapshot.hasError
              ? _Retry(
                  message: 'Could not open this query.',
                  retry: () => setState(() {
                    _ticket = widget.repository.watchTicket(widget.ticketId);
                  }),
                )
              : ticket == null
              ? Center(
                  child: snapshot.hasData
                      ? const Text('This query is unavailable.')
                      : const CircularProgressIndicator(),
                )
              : Column(
                  children: [
                    ListTile(
                      title: Text(resolved ? 'Resolved' : 'Open'),
                      trailing: resolved
                          ? null
                          : TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _update('resolve'),
                              child: const Text('Resolve'),
                            ),
                    ),
                    Expanded(child: _conversation(ticket, resolved)),
                    if (!resolved)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _reply,
                                enabled: !_busy,
                                maxLength: 2000,
                                maxLines: 4,
                                minLines: 1,
                                decoration: const InputDecoration(
                                  labelText: 'Reply',
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _busy ? null : () => _update('reply'),
                              tooltip: 'Send reply',
                              icon: const Icon(Icons.send_outlined),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      );
    },
  );

  Widget _conversation(Map<String, dynamic> ticket, bool resolved) =>
      StreamBuilder<SupportPage>(
        stream: _messages,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _Retry(
              message: 'Could not load messages.',
              retry: () => setState(() => _messages = _watchMessages()),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.requireData.docs;
          final opener = widget.uid == ticket['openerUid'];
          final revision = ticket['revision'] as int;
          if (docs.isNotEmpty &&
              docs.first.get('revision') == revision - (resolved ? 1 : 0)) {
            _markRead(
              revision,
              ticket[opener ? 'openerRead' : 'recipientRead'] as int,
            );
          }
          return ListView(
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final doc in docs)
                Card(
                  child: ListTile(
                    title: Text(
                      doc.get('side') == 'opener'
                          ? ticket['openerName'] as String
                          : ticket['recipientName'] as String,
                    ),
                    subtitle: SelectableText(doc.get('body') as String),
                  ),
                ),
              if (docs.length == _pageSize)
                TextButton(
                  onPressed: () => setState(() {
                    _pageSize += 40;
                    _messages = _watchMessages();
                  }),
                  child: const Text('Load earlier messages'),
                ),
            ],
          );
        },
      );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.retry});

  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message),
        TextButton(onPressed: retry, child: const Text('Try again')),
      ],
    ),
  );
}
