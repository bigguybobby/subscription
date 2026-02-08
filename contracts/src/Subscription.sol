// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Subscription — Recurring ERC20 payments with auto-renewal
interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

contract Subscription {
    struct Plan {
        uint256 price;
        uint256 interval; // seconds
        bool active;
    }

    struct Sub {
        uint256 planId;
        uint256 start;
        uint256 nextPayment;
        bool active;
    }

    IERC20 public immutable token;
    address public owner;
    uint256 public planCount;
    mapping(uint256 => Plan) public plans;
    mapping(address => Sub) public subs;
    uint256 public totalCollected;

    event PlanCreated(uint256 indexed id, uint256 price, uint256 interval);
    event PlanToggled(uint256 indexed id, bool active);
    event Subscribed(address indexed user, uint256 indexed planId);
    event Renewed(address indexed user, uint256 indexed planId);
    event Cancelled(address indexed user);

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }

    constructor(address _token) {
        require(_token != address(0), "zero token");
        token = IERC20(_token);
        owner = msg.sender;
    }

    function createPlan(uint256 _price, uint256 _interval) external onlyOwner returns (uint256 id) {
        require(_price > 0, "zero price");
        require(_interval >= 1 hours, "too short");
        id = planCount++;
        plans[id] = Plan(_price, _interval, true);
        emit PlanCreated(id, _price, _interval);
    }

    function togglePlan(uint256 _id) external onlyOwner {
        require(_id < planCount, "no plan");
        plans[_id].active = !plans[_id].active;
        emit PlanToggled(_id, plans[_id].active);
    }

    function subscribe(uint256 _planId) external {
        Plan storage p = plans[_planId];
        require(p.active, "plan not active");
        require(!subs[msg.sender].active, "already subscribed");

        require(token.transferFrom(msg.sender, owner, p.price), "payment failed");

        subs[msg.sender] = Sub(_planId, block.timestamp, block.timestamp + p.interval, true);
        totalCollected += p.price;
        emit Subscribed(msg.sender, _planId);
    }

    function renew(address _subscriber) external {
        Sub storage s = subs[_subscriber];
        require(s.active, "not subscribed");
        require(block.timestamp >= s.nextPayment, "not due");

        Plan storage p = plans[s.planId];
        require(p.active, "plan not active");

        require(token.transferFrom(_subscriber, owner, p.price), "payment failed");
        s.nextPayment += p.interval;
        totalCollected += p.price;
        emit Renewed(_subscriber, s.planId);
    }

    function cancel() external {
        Sub storage s = subs[msg.sender];
        require(s.active, "not subscribed");
        s.active = false;
        emit Cancelled(msg.sender);
    }

    function isActive(address _user) external view returns (bool) {
        Sub storage s = subs[_user];
        return s.active && block.timestamp < s.nextPayment;
    }

    function timeUntilRenewal(address _user) external view returns (uint256) {
        Sub storage s = subs[_user];
        if (!s.active || block.timestamp >= s.nextPayment) return 0;
        return s.nextPayment - block.timestamp;
    }
}
