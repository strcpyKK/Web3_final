// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title GatherEvents
/// @notice On-chain event registration and 30-second QR check-in prototype.
contract GatherEvents {
    uint64 public constant QR_WINDOW_SECONDS = 30;

    struct EventData {
        uint256 id;
        address organizer;
        string title;
        string description;
        uint64 registrationDeadline;
        bool ended;
        bool deleted;
        uint256 attendeeCount;
        uint256 checkinCount;
    }

    uint256 public nextEventId = 1;

    mapping(uint256 => EventData) private eventById;
    mapping(uint256 => address[]) private attendeeAddresses;
    mapping(uint256 => address[]) private checkinAddresses;
    mapping(uint256 => mapping(address => bool)) private registered;
    mapping(uint256 => mapping(address => bool)) private checkedIn;
    mapping(uint256 => mapping(address => bool)) private everAdded;

    event EventCreated(uint256 indexed eventId, address indexed organizer);
    event Registered(uint256 indexed eventId, address indexed attendee);
    event RegistrationCancelled(uint256 indexed eventId, address indexed attendee);
    event CheckedIn(uint256 indexed eventId, address indexed attendee, uint64 window);
    event EventEnded(uint256 indexed eventId);
    event EventDeleted(uint256 indexed eventId);

    modifier eventExists(uint256 eventId) {
        require(eventById[eventId].id != 0, "Event does not exist");
        _;
    }

    modifier visible(uint256 eventId) {
        require(!eventById[eventId].deleted, "Event is deleted");
        _;
    }

    function createEvent(
        string calldata title,
        string calldata description,
        uint64 registrationDeadline
    ) external returns (uint256 eventId) {
        require(bytes(title).length > 0 && bytes(title).length <= 80, "Invalid title");
        require(bytes(description).length <= 500, "Description too long");
        require(registrationDeadline > block.timestamp, "Deadline must be in future");

        eventId = nextEventId++;
        eventById[eventId] = EventData({
            id: eventId,
            organizer: msg.sender,
            title: title,
            description: description,
            registrationDeadline: registrationDeadline,
            ended: false,
            deleted: false,
            attendeeCount: 0,
            checkinCount: 0
        });
        emit EventCreated(eventId, msg.sender);
    }

    function registerForEvent(uint256 eventId)
        external
        eventExists(eventId)
        visible(eventId)
    {
        EventData storage e = eventById[eventId];
        require(!e.ended, "Event has ended");
        require(block.timestamp < e.registrationDeadline, "Registration closed");
        require(!registered[eventId][msg.sender], "Already registered");

        registered[eventId][msg.sender] = true;
        if (!everAdded[eventId][msg.sender]) {
            everAdded[eventId][msg.sender] = true;
            attendeeAddresses[eventId].push(msg.sender);
        }
        e.attendeeCount++;
        emit Registered(eventId, msg.sender);
    }

    function cancelRegistration(uint256 eventId)
        external
        eventExists(eventId)
        visible(eventId)
    {
        EventData storage e = eventById[eventId];
        require(!e.ended, "Event has ended");
        require(block.timestamp < e.registrationDeadline, "Registration closed");
        require(registered[eventId][msg.sender], "Not registered");

        registered[eventId][msg.sender] = false;
        e.attendeeCount--;
        emit RegistrationCancelled(eventId, msg.sender);
    }

    function checkIn(uint256 eventId, uint64 window)
        external
        eventExists(eventId)
        visible(eventId)
    {
        EventData storage e = eventById[eventId];
        require(!e.ended, "Event has ended");
        require(registered[eventId][msg.sender], "Registration required");
        require(!checkedIn[eventId][msg.sender], "Already checked in");
        require(
            window == uint64(block.timestamp / QR_WINDOW_SECONDS),
            "QR window expired"
        );

        checkedIn[eventId][msg.sender] = true;
        checkinAddresses[eventId].push(msg.sender);
        e.checkinCount++;
        emit CheckedIn(eventId, msg.sender, window);
    }

    function endEvent(uint256 eventId)
        external
        eventExists(eventId)
        visible(eventId)
    {
        EventData storage e = eventById[eventId];
        require(msg.sender == e.organizer, "Organizer only");
        require(!e.ended, "Already ended");
        e.ended = true;
        emit EventEnded(eventId);
    }

    function deleteEvent(uint256 eventId)
        external
        eventExists(eventId)
        visible(eventId)
    {
        EventData storage e = eventById[eventId];
        require(msg.sender == e.organizer, "Organizer only");
        e.deleted = true;
        emit EventDeleted(eventId);
    }

    function getEvent(uint256 eventId)
        external
        view
        eventExists(eventId)
        visible(eventId)
        returns (EventData memory)
    {
        return eventById[eventId];
    }

    function getActiveEvents() external view returns (uint256[] memory) {
        uint256 count;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (!eventById[id].deleted) count++;
        }
        uint256[] memory ids = new uint256[](count);
        uint256 index;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (!eventById[id].deleted) ids[index++] = id;
        }
        return ids;
    }

    function getMyCreatedEvents() external view returns (uint256[] memory) {
        uint256 count;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (eventById[id].organizer == msg.sender && !eventById[id].deleted) count++;
        }
        uint256[] memory ids = new uint256[](count);
        uint256 index;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (eventById[id].organizer == msg.sender && !eventById[id].deleted) {
                ids[index++] = id;
            }
        }
        return ids;
    }

    function getMyJoinedEvents() external view returns (uint256[] memory) {
        uint256 count;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (registered[id][msg.sender] && !eventById[id].deleted) count++;
        }
        uint256[] memory ids = new uint256[](count);
        uint256 index;
        for (uint256 id = 1; id < nextEventId; id++) {
            if (registered[id][msg.sender] && !eventById[id].deleted) {
                ids[index++] = id;
            }
        }
        return ids;
    }

    function getAttendees(uint256 eventId)
        external
        view
        eventExists(eventId)
        visible(eventId)
        returns (address[] memory)
    {
        address[] storage all = attendeeAddresses[eventId];
        address[] memory result = new address[](eventById[eventId].attendeeCount);
        uint256 index;
        for (uint256 i; i < all.length; i++) {
            if (registered[eventId][all[i]]) result[index++] = all[i];
        }
        return result;
    }

    function getCheckins(uint256 eventId)
        external
        view
        eventExists(eventId)
        visible(eventId)
        returns (address[] memory)
    {
        return checkinAddresses[eventId];
    }

    function isRegistered(uint256 eventId, address attendee)
        external
        view
        eventExists(eventId)
        visible(eventId)
        returns (bool)
    {
        return registered[eventId][attendee];
    }
}
