import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../models/business_access.dart';
import '../services/business_applications.dart';
import 'business_module_components.dart';

class BusinessProfileEditor extends StatefulWidget {
  const BusinessProfileEditor({
    super.key,
    required this.loadWorkspace,
    required this.loadDraft,
    required this.buildForm,
  });

  final Future<BusinessWorkspaceResolution> Function() loadWorkspace;
  final Future<BusinessRegistrationDraft> Function() loadDraft;
  final Widget Function(BusinessWorkspaceResolution, BusinessRegistrationDraft)
  buildForm;

  @override
  State<BusinessProfileEditor> createState() => _BusinessProfileEditorState();
}

class _BusinessProfileEditorState extends State<BusinessProfileEditor> {
  late var _editor = _loadEditor();

  Future<(BusinessWorkspaceResolution, BusinessRegistrationDraft)>
  _loadEditor() async {
    final results = await Future.wait<Object>([
      Future.sync(widget.loadWorkspace),
      Future.sync(widget.loadDraft),
    ], eagerError: true);
    return (
      results[0] as BusinessWorkspaceResolution,
      results[1] as BusinessRegistrationDraft,
    );
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(BusinessWorkspaceResolution, BusinessRegistrationDraft)>(
        future: _editor,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData) {
            final (workspace, draft) = snapshot.requireData;
            return widget.buildForm(workspace, draft);
          }
          return Scaffold(
            appBar: AppBar(title: const Text('Edit business details')),
            body: SafeArea(
              child:
                  snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasError
                  ? BusinessPageBody(
                      children: [
                        BusinessEmptyState(
                          title: 'Could not open the editor',
                          message: accountError(snapshot.error!),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _editor = _loadEditor();
                          }),
                          child: const Text('Try again'),
                        ),
                      ],
                    )
                  : const FormSkeleton(label: 'Loading business details'),
            ),
          );
        },
      );
}
