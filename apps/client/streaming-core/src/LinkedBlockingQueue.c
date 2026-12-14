#include "LinkedBlockingQueue.h"
#include <errno.h>

// Only destroy a queue once its producers and consumer have exited.
PLINKED_BLOCKING_QUEUE_ENTRY LbqDestroyLinkedBlockingQueue(PLINKED_BLOCKING_QUEUE queue) {
    LC_ASSERT(queue->shutdown || queue->draining || queue->currentSize == 0);
    LC_ASSERT(queue->waitingProducers == 0);
    pthread_cond_destroy(&queue->space);
    pthread_cond_destroy(&queue->cond);
    pthread_mutex_destroy(&queue->mutex);
    return queue->head;
}

int LbqInitializeLinkedBlockingQueue(PLINKED_BLOCKING_QUEUE queue, int sizeBound) {
    if (sizeBound <= 0) return EINVAL;
    memset(queue, 0, sizeof(*queue));
    int err = pthread_mutex_init(&queue->mutex, NULL);
    if (err) return err;
    err = pthread_cond_init(&queue->cond, NULL);
    if (!err) {
        err = pthread_cond_init(&queue->space, NULL);
        if (!err) {
            queue->sizeBound = sizeBound;
            return 0;
        }
        pthread_cond_destroy(&queue->cond);
    }
    pthread_mutex_destroy(&queue->mutex);
    return err;
}

PLINKED_BLOCKING_QUEUE_ENTRY LbqFlushQueueItems(PLINKED_BLOCKING_QUEUE queue) {
    pthread_mutex_lock(&queue->mutex);
    PLINKED_BLOCKING_QUEUE_ENTRY head = queue->head;
    queue->head = queue->tail = NULL;
    queue->currentSize = 0;
    if (queue->waitingProducers) pthread_cond_broadcast(&queue->space);
    pthread_mutex_unlock(&queue->mutex);
    return head;
}

static void closeQueue(PLINKED_BLOCKING_QUEUE queue, bool drain) {
    pthread_mutex_lock(&queue->mutex);
    if (drain) queue->draining = true;
    else queue->shutdown = true;
    pthread_cond_broadcast(&queue->cond);
    pthread_cond_broadcast(&queue->space);
    pthread_mutex_unlock(&queue->mutex);
}

void LbqSignalQueueShutdown(PLINKED_BLOCKING_QUEUE queue) { closeQueue(queue, false); }
void LbqSignalQueueDrain(PLINKED_BLOCKING_QUEUE queue) { closeQueue(queue, true); }

void LbqSignalQueueUserWake(PLINKED_BLOCKING_QUEUE queue) {
    pthread_mutex_lock(&queue->mutex);
    queue->pendingUserWake = true;
    pthread_cond_signal(&queue->cond);
    pthread_mutex_unlock(&queue->mutex);
}

int LbqGetItemCount(PLINKED_BLOCKING_QUEUE queue) {
    pthread_mutex_lock(&queue->mutex);
    int count = queue->currentSize;
    pthread_mutex_unlock(&queue->mutex);
    return count;
}

int LbqOfferQueueItemTimed(PLINKED_BLOCKING_QUEUE queue, void* data,
                          PLINKED_BLOCKING_QUEUE_ENTRY entry, unsigned timeoutMs,
                          bool (*canReplaceTail)(const void* tailData),
                          void** replacedData) {
    struct timespec deadline;
    bool waiting = false;
    int result = LBQ_SUCCESS;
    if (replacedData) *replacedData = NULL;
    LC_ASSERT(!canReplaceTail || replacedData);
    entry->flink = NULL;
    entry->data = data;
    pthread_mutex_lock(&queue->mutex);
    for (;;) {
        if (queue->shutdown || queue->draining) {
            result = LBQ_INTERRUPTED;
            break;
        }
        // Recheck ordering barriers under the consumer's lock after each wake.
        PLINKED_BLOCKING_QUEUE_ENTRY tail = queue->tail;
        if (canReplaceTail && tail && canReplaceTail(tail->data)) {
            *replacedData = tail->data;
            entry->blink = tail->blink;
            if (entry->blink) entry->blink->flink = entry;
            else queue->head = entry;
            queue->tail = entry;
            break;
        }
        if (queue->currentSize < queue->sizeBound) {
            entry->blink = tail;
            if (tail) tail->flink = entry;
            else queue->head = entry;
            queue->tail = entry;
            queue->currentSize++;
            if (!tail) pthread_cond_signal(&queue->cond);
            break;
        }
        if (!timeoutMs) {
            result = LBQ_BOUND_EXCEEDED;
            break;
        }
        if (!waiting) {
            deadline = PltDeadlineAfterMs(timeoutMs);
            waiting = true;
        }
        queue->waitingProducers++;
        int err = PltWaitUntil(&queue->space, &queue->mutex, &deadline);
        queue->waitingProducers--;
        // Recheck the predicate once on a timeout racing a dequeue.
        if (err) timeoutMs = 0;
    }
    pthread_mutex_unlock(&queue->mutex);
    return result;
}

int LbqOfferQueueItem(PLINKED_BLOCKING_QUEUE queue, void* data, PLINKED_BLOCKING_QUEUE_ENTRY entry) {
    return LbqOfferQueueItemTimed(queue, data, entry, 0, NULL, NULL);
}

int LbqOfferQueueItemReplacingTail(PLINKED_BLOCKING_QUEUE queue, void* data,
                                   PLINKED_BLOCKING_QUEUE_ENTRY entry,
                                   bool (*canReplaceTail)(const void* tailData), void** replacedData) {
    LC_ASSERT(canReplaceTail && replacedData);
    return LbqOfferQueueItemTimed(queue, data, entry, 0, canReplaceTail, replacedData);
}

static int takeQueueElement(PLINKED_BLOCKING_QUEUE queue, void** data, bool wait,
                            bool (*matches)(const void*, const void*), const void* context) {
    pthread_mutex_lock(&queue->mutex);
    while (wait && !queue->head && !queue->draining && !queue->shutdown && !queue->pendingUserWake) {
        pthread_cond_wait(&queue->cond, &queue->mutex);
    }
    int result;
    PLINKED_BLOCKING_QUEUE_ENTRY entry = queue->head;
    if (queue->shutdown) {
        result = LBQ_INTERRUPTED;
    } else if (wait && queue->pendingUserWake) {
        queue->pendingUserWake = false;
        result = LBQ_USER_WAKE;
    } else if (!entry) {
        result = queue->draining ? LBQ_INTERRUPTED : LBQ_NO_ELEMENT;
    } else if (matches && !matches(entry->data, context)) {
        result = LBQ_NO_ELEMENT;
    } else {
        queue->head = entry->flink;
        if (queue->head) queue->head->blink = NULL;
        else queue->tail = NULL;
        queue->currentSize--;
        *data = entry->data;
        if (queue->waitingProducers) pthread_cond_signal(&queue->space);
        result = LBQ_SUCCESS;
    }
    pthread_mutex_unlock(&queue->mutex);
    return result;
}

int LbqPollQueueElement(PLINKED_BLOCKING_QUEUE queue, void** data) {
    return takeQueueElement(queue, data, false, NULL, NULL);
}

int LbqPollQueueElementIf(PLINKED_BLOCKING_QUEUE queue, void** data,
                          bool (*matches)(const void*, const void*), const void* context) {
    LC_ASSERT(matches);
    return takeQueueElement(queue, data, false, matches, context);
}

int LbqWaitForQueueElement(PLINKED_BLOCKING_QUEUE queue, void** data) {
    return takeQueueElement(queue, data, true, NULL, NULL);
}
