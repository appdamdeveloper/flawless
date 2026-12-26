package com.appdam.flawless

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.IOException

/** Every file inside the chosen folder, with its path starting at that folder. */
fun listFolder(resolver: ContentResolver, tree: Uri): List<Map<String, String>> {
    val files = mutableListOf<Map<String, String>>()
    val rootId = DocumentsContract.getTreeDocumentId(tree)
    val root = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
    var rootName = "Folder"
    val nameColumn = arrayOf(Document.COLUMN_DISPLAY_NAME)
    resolver.query(root, nameColumn, null, null, null)?.use {
        if (it.moveToFirst()) rootName = it.getString(0) ?: rootName
    }

    fun walk(id: String, path: String) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_FLAGS,
        )
        val cursor = resolver.query(children, columns, null, null, null)
            ?: throw IOException("Cannot read the folder")
        cursor.use {
            while (it.moveToNext()) {
                val childId = it.getString(0)
                val name = (it.getString(1) ?: "file").replace('/', '_')
                val child = "$path/$name"
                if (it.getString(2) == Document.MIME_TYPE_DIR) {
                    walk(childId, child)
                } else if (it.getInt(3) and Document.FLAG_VIRTUAL_DOCUMENT == 0) {
                    // Virtual files (online documents) have no bytes to send.
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, childId)
                    files.add(mapOf("uri" to uri.toString(), "path" to child))
                }
            }
        }
    }

    walk(rootId, rootName.replace('/', '_'))
    return files
}
