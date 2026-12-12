# Deliver feedback from the local store

Felix asked “我发了一条，标注他去哪里了。” and “你开票做这个闭环吗？” about a saved annotation with no response. He approved the receipt and feedback views with “按你的推荐做吧。”

Bind an exact project name to a Factorium checkout on the host. The project may have a different display name and the images may arrive outside a repository. Without a binding the review stays local. Unbinding stops automatic delivery of future notes. Existing annotations require an explicit send unless already queued.

The annotation transaction queues a new bound pin once. While serving, one sender holds a file lock beside the canonical store. It tries the project's tracked issues newest first. Factorium decides whether each comment can still reach the worker. Only a definitive refusal for landing, closure or a human wait permits trying another issue. Otherwise keep the failure visible. File a new review when none accepts. This follows decision 0033 in Lightbox without sharing storage.

Record the target before the call. On retry or restart reconcile the store and annotation marker against that issue's comments or the filed issue, including closed work. Keep the marker intact. A retry compares the last attempt to avoid queuing twice.

Give the worker a scoped command to retrieve the original image and feedback. Keep private command details out of the browser. Show progress from linked receipts and confirm delivery once in the submitting tab. Count each unanswered note independently across projects. Only a response to that annotation changes its handling, even after closure or a new version.
